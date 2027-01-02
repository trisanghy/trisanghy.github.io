/**
 * GitHub Atomic Proxy + Remote MCP Server v2.4.0 for trisanghy/*
 * ---------------------------------------------------------------------------
 * Deploy on Cloudflare Workers (Free Tier: 100,000 req/day).
 *
 * Required Secrets:
 *   1. GITHUB_PAT    : Fine-grained or classic GitHub PAT (repo + actions + workflow)
 *   2. PROXY_SECRET  : Custom passphrase (X-Proxy-Key, Authorization: Bearer, or ?key=)
 *
 * Safety Guardrails:
 *   - All write operations strictly locked to owner "trisanghy"
 *   - External read-only tools strictly restricted to public repositories
 *   - Zero repo deletion, zero branch deletion, zero force-push (force: false)
 */

const ALLOWED_OWNER = "trisanghy";
const GH_API = "https://api.github.com";
const USER_AGENT = "trisanghy-github-atomic-proxy/2.4.0";
const MAX_READ_FILES = 40;
const MAX_PUSH_FILES = 35;

const CORS_HEADERS = {
  "Access-Control-Allow-Origin": "*",
  "Access-Control-Allow-Methods": "GET, POST, DELETE, OPTIONS",
  "Access-Control-Allow-Headers": "Content-Type, Authorization, X-Proxy-Key, Mcp-Session-Id",
  "Access-Control-Expose-Headers": "Mcp-Session-Id",
};

function jsonResp(data, status = 200, extraHeaders = {}) {
  return new Response(JSON.stringify(data, null, 2), {
    status,
    headers: {
      "Content-Type": "application/json; charset=utf-8",
      "Cache-Control": "no-store",
      ...CORS_HEADERS,
      ...extraHeaders,
    },
  });
}

function htmlResp(html, status = 200) {
  return new Response(html, {
    status,
    headers: { "Content-Type": "text/html; charset=utf-8", "Cache-Control": "no-store" },
  });
}

function timingSafeEqual(a, b) {
  if (typeof a !== "string" || typeof b !== "string") return false;
  const enc = new TextEncoder();
  const ab = enc.encode(a);
  const bb = enc.encode(b);
  if (ab.length !== bb.length) return false;
  let diff = 0;
  for (let i = 0; i < ab.length; i++) diff |= ab[i] ^ bb[i];
  return diff === 0;
}

function extractAuthKey(request, url) {
  const xKey = request.headers.get("X-Proxy-Key");
  if (xKey) return xKey.trim();
  const auth = request.headers.get("Authorization") || "";
  if (/^Bearer\s+/i.test(auth)) return auth.replace(/^Bearer\s+/i, "").trim();
  const qKey = url.searchParams.get("key");
  if (qKey) return qKey.trim();
  return "";
}

function utf8ToBase64(str) {
  const bytes = new TextEncoder().encode(str);
  let bin = "";
  for (let i = 0; i < bytes.length; i += 0x8000) {
    bin += String.fromCharCode(...bytes.subarray(i, i + 0x8000));
  }
  return btoa(bin);
}

function base64ToUtf8(b64) {
  const bin = atob(b64.replace(/\s+/g, ""));
  const bytes = new Uint8Array(bin.length);
  for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
  return new TextDecoder("utf-8").decode(bytes);
}

function validateRepo(repo) {
  if (typeof repo !== "string") throw new Error("Invalid repository name");
  let clean = repo.trim().replace(/^https?:\/\/github\.com\//i, "").replace(/\.git$/i, "");
  if (clean.toLowerCase().startsWith(`${ALLOWED_OWNER.toLowerCase()}/`)) {
    clean = clean.slice(ALLOWED_OWNER.length + 1);
  }
  if (!/^[A-Za-z0-9._-]+$/.test(clean)) {
    throw new Error("Invalid repository name (expected bare repo name under trisanghy)");
  }
  return `${ALLOWED_OWNER}/${clean}`;
}

function validatePublicRepo(repo, ownerArg) {
  if (typeof repo !== "string") throw new Error("Invalid repository name");
  let clean = repo
    .trim()
    .replace(/^https?:\/\/github\.com\//i, "")
    .replace(/\.git$/i, "")
    .replace(/\/+$/, "");
  let owner = typeof ownerArg === "string" ? ownerArg.trim() : "";
  let name = clean;
  if (clean.includes("/")) {
    const parts = clean.split("/").filter(Boolean);
    if (parts.length < 2) throw new Error("Invalid public repository (expected owner/repo)");
    owner = parts[0];
    name = parts[1];
  }
  if (!owner || !/^[A-Za-z0-9-]+$/.test(owner)) {
    throw new Error("Invalid public repository owner (expected owner/repo)");
  }
  if (!name || !/^[A-Za-z0-9._-]+$/.test(name)) {
    throw new Error("Invalid public repository name (expected owner/repo)");
  }
  return { fullRepo: `${owner}/${name}`, owner, repo: name };
}

async function resolvePublicRepoBranch(env, target, branchArg) {
  const meta = await ghJson(env, `/repos/${target.fullRepo}`);
  if (meta.private && target.owner.toLowerCase() !== ALLOWED_OWNER.toLowerCase()) {
    throw new Error(`Refused: ${target.fullRepo} is not a public repository`);
  }
  return branchArg ? validateBranch(branchArg) : validateBranch(meta.default_branch || "main");
}

function validateBranch(branch) {
  if (typeof branch !== "string" || !branch.trim() || branch.includes("..")) {
    throw new Error("Invalid branch name");
  }
  return branch.trim();
}

function encodeBranch(branch) {
  return branch.split("/").map(encodeURIComponent).join("/");
}

async function ghFetch(env, path, options = {}) {
  const url = path.startsWith("http") ? path : `${GH_API}${path}`;
  const headers = {
    Authorization: `Bearer ${env.GITHUB_PAT}`,
    Accept: "application/vnd.github+json",
    "X-GitHub-Api-Version": "2022-11-28",
    "User-Agent": USER_AGENT,
    ...(options.headers || {}),
  };
  if (options.body && !headers["Content-Type"]) {
    headers["Content-Type"] = "application/json";
  }
  return await fetch(url, {
    method: options.method || "GET",
    headers,
    body: options.body ? JSON.stringify(options.body) : undefined,
    redirect: options.redirect || "follow",
  });
}

async function ghJson(env, path, options = {}) {
  const resp = await ghFetch(env, path, options);
  const text = await resp.text();
  let parsed = null;
  try {
    parsed = text ? JSON.parse(text) : null;
  } catch {
    parsed = { raw: text };
  }
  if (!resp.ok) {
    const err = new Error(`GitHub API ${resp.status}: ${parsed?.message || text || "Error"}`);
    err.status = resp.status;
    err.details = parsed;
    throw err;
  }
  return parsed;
}

async function fetchJobErrorSnippet(env, fullRepo, jobId) {
  const resp = await ghFetch(env, `/repos/${fullRepo}/actions/jobs/${jobId}/logs`, {
    redirect: "manual",
  });
  let logText = "";
  if (resp.status >= 300 && resp.status < 400) {
    const loc = resp.headers.get("Location");
    if (!loc) return "(No redirect location for job log)";
    const blobResp = await fetch(loc, { headers: { "User-Agent": USER_AGENT } });
    if (!blobResp.ok) return `(Failed to fetch log blob: HTTP ${blobResp.status})`;
    logText = await blobResp.text();
  } else if (resp.ok) {
    logText = await resp.text();
  } else {
    return `(Failed to fetch job log: HTTP ${resp.status})`;
  }
  const lines = logText.split(/\r?\n/);
  const errorLines = lines.filter((l) =>
    /(^|[\s:])(error:|e:|FAIL|FAILURE|BUILD FAILED|Unresolved reference|ambiguous use|invalid redeclaration|Build failed|Exception|Traceback|SyntaxError|TypeError|Process completed with exit code|fatal:)/i.test(l)
  );
  return (errorLines.length > 0 ? errorLines.slice(-40) : lines.slice(-50)).join("\n");
}

// ---------------------------------------------------------------------------
// Core Operations (REST + MCP)
// ---------------------------------------------------------------------------

async function coreListRepos(env, args = {}) {
  const perPage = Math.min(Math.max(Number(args.per_page) || 50, 1), 100);
  let repos = [];
  try {
    const raw = await ghJson(env, `/user/repos?affiliation=owner&sort=updated&per_page=${perPage}`);
    repos = raw.filter((r) => r.owner?.login?.toLowerCase() === ALLOWED_OWNER.toLowerCase());
  } catch {
    repos = await ghJson(env, `/users/${ALLOWED_OWNER}/repos?sort=updated&per_page=${perPage}`);
  }
  return {
    ok: true,
    owner: ALLOWED_OWNER,
    count: repos.length,
    repos: repos.map((r) => ({
      name: r.name,
      private: r.private,
      default_branch: r.default_branch,
      updated_at: r.updated_at,
      html_url: r.html_url,
      description: r.description,
    })),
  };
}

async function coreListBranches(env, args) {
  const fullRepo = validateRepo(args.repo);
  const branches = await ghJson(env, `/repos/${fullRepo}/branches?per_page=100`);
  return {
    ok: true,
    repo: fullRepo,
    count: branches.length,
    branches: branches.map((b) => ({ name: b.name, sha: b.commit.sha, protected: b.protected })),
  };
}

async function coreCreateBranch(env, args) {
  const fullRepo = validateRepo(args.repo);
  const newBranch = validateBranch(args.new_branch);
  const fromBranch = args.from_branch ? validateBranch(args.from_branch) : null;
  let sha = args.from_sha || null;
  if (!sha) {
    if (!fromBranch) throw new Error("Provide from_branch or from_sha");
    const ref = await ghJson(env, `/repos/${fullRepo}/git/ref/heads/${encodeBranch(fromBranch)}`);
    sha = ref.object.sha;
  }
  const created = await ghJson(env, `/repos/${fullRepo}/git/refs`, {
    method: "POST",
    body: { ref: `refs/heads/${newBranch}`, sha },
  });
  return { ok: true, repo: fullRepo, branch: newBranch, ref: created.ref, sha: created.object.sha };
}

async function coreListTree(env, args) {
  const fullRepo = validateRepo(args.repo);
  const branch = validateBranch(args.branch);
  const prefix = typeof args.prefix === "string" ? args.prefix.trim().replace(/^\/+/, "") : "";
  const ref = await ghJson(env, `/repos/${fullRepo}/git/ref/heads/${encodeBranch(branch)}`);
  const commit = await ghJson(env, `/repos/${fullRepo}/git/commits/${ref.object.sha}`);
  const tree = await ghJson(env, `/repos/${fullRepo}/git/trees/${commit.tree.sha}?recursive=1`);
  let entries = (tree.tree || [])
    .filter((item) => item.type === "blob")
    .map((item) => ({ path: item.path, size: item.size || 0 }));
  if (prefix) {
    entries = entries.filter(
      (e) => e.path === prefix || e.path.startsWith(prefix.endsWith("/") ? prefix : `${prefix}/`) || e.path.startsWith(prefix)
    );
  }
  return {
    ok: true,
    repo: fullRepo,
    branch,
    prefix: prefix || null,
    truncated: Boolean(tree.truncated),
    count: entries.length,
    files: entries,
  };
}

async function fetchFileBase64(env, fullRepo, cleanPath, ref) {
  const encoded = cleanPath.split("/").map(encodeURIComponent).join("/");
  const data = await ghJson(env, `/repos/${fullRepo}/contents/${encoded}?ref=${encodeURIComponent(ref)}`);
  let rawB64 = data.encoding === "base64" && typeof data.content === "string" ? data.content : "";
  if (!rawB64 && data.sha) {
    const blobData = await ghJson(env, `/repos/${fullRepo}/git/blobs/${data.sha}`);
    if (blobData.encoding === "base64" && typeof blobData.content === "string") rawB64 = blobData.content;
  }
  if (!rawB64) throw new Error(`Unable to load base64 content for ${cleanPath}`);
  return { sha: data.sha, size: data.size, base64: rawB64 };
}

function sliceFileContent(text, args) {
  const lines = text.split(/\r?\n/);
  const totalLines = lines.length;
  if (typeof args.search_text === "string" && args.search_text.length > 0) {
    const needle = args.case_sensitive ? args.search_text : args.search_text.toLowerCase();
    const ctx = Math.min(Math.max(Number(args.context_lines) || 12, 0), 80);
    const hits = [];
    for (let i = 0; i < lines.length; i++) {
      const hay = args.case_sensitive ? lines[i] : lines[i].toLowerCase();
      if (hay.includes(needle)) {
        const s = Math.max(0, i - ctx);
        const e = Math.min(lines.length, i + ctx + 1);
        hits.push({
          match_line: i + 1,
          start_line: s + 1,
          end_line: e,
          snippet: lines.slice(s, e).map((l, idx) => `${s + idx + 1}: ${l}`).join("\n"),
        });
        if (hits.length >= 20) break;
      }
    }
    return { total_lines: totalLines, matches_count: hits.length, matches: hits };
  }
  if (args.start_line || args.end_line) {
    const start = Math.min(Math.max(Number(args.start_line) || 1, 1), totalLines);
    const end = Math.min(Math.max(Number(args.end_line) || Math.min(start + 299, totalLines), start), totalLines);
    return {
      total_lines: totalLines,
      start_line: start,
      end_line: end,
      content: lines.slice(start - 1, end).map((l, idx) => `${start + idx}: ${l}`).join("\n"),
    };
  }
  return { total_lines: totalLines, content: text };
}

async function coreReadFiles(env, args) {
  const fullRepo = validateRepo(args.repo);
  const branch = validateBranch(args.branch);
  let paths = Array.isArray(args.paths) ? args.paths.map((p) => String(p).replace(/^\/+/, "")) : [];
  if (paths.length === 0 && typeof args.prefix === "string" && args.prefix.trim()) {
    const listed = await coreListTree(env, { repo: args.repo, branch, prefix: args.prefix });
    const textExt = /\.(kt|kts|swift|py|js|ts|tsx|jsx|json|yml|yaml|md|txt|xml|gradle|plist|toml|cs|xaml|csproj|sh|html|css|svg)$/i;
    paths = listed.files
      .filter((f) => f.size <= 350000 && (args.include_all || textExt.test(f.path)))
      .slice(0, MAX_READ_FILES)
      .map((f) => f.path);
  }
  if (paths.length === 0) {
    return { ok: false, error: "Provide paths[] (1..50) or a prefix matching readable files" };
  }
  paths = paths.slice(0, MAX_READ_FILES);

  const results = {};
  await Promise.all(
    paths.map(async (cleanPath) => {
      try {
        const fileData = await fetchFileBase64(env, fullRepo, cleanPath, branch);
        const text = base64ToUtf8(fileData.base64);
        results[cleanPath] = {
          ok: true,
          sha: fileData.sha,
          size: fileData.size,
          ...sliceFileContent(text, args),
        };
      } catch (err) {
        results[cleanPath] = { ok: false, error: err.message };
      }
    })
  );
  return { ok: true, repo: fullRepo, branch, count: Object.keys(results).length, files: results };
}

async function coreListPublicTree(env, args) {
  const target = validatePublicRepo(args.repo, args.owner);
  const branch = await resolvePublicRepoBranch(env, target, args.branch);
  const prefix = typeof args.prefix === "string" ? args.prefix.trim().replace(/^\/+/, "") : "";
  const ref = await ghJson(env, `/repos/${target.fullRepo}/git/ref/heads/${encodeBranch(branch)}`);
  const commit = await ghJson(env, `/repos/${target.fullRepo}/git/commits/${ref.object.sha}`);
  const tree = await ghJson(env, `/repos/${target.fullRepo}/git/trees/${commit.tree.sha}?recursive=1`);
  let entries = (tree.tree || [])
    .filter((item) => item.type === "blob")
    .map((item) => ({ path: item.path, size: item.size || 0 }));
  if (prefix) {
    entries = entries.filter(
      (e) => e.path === prefix || e.path.startsWith(prefix.endsWith("/") ? prefix : `${prefix}/`) || e.path.startsWith(prefix)
    );
  }
  return {
    ok: true,
    read_only_public: true,
    repo: target.fullRepo,
    branch,
    prefix: prefix || null,
    truncated: Boolean(tree.truncated),
    count: entries.length,
    files: entries,
  };
}

async function coreReadPublicFiles(env, args) {
  const target = validatePublicRepo(args.repo, args.owner);
  const branch = await resolvePublicRepoBranch(env, target, args.branch);
  let paths = Array.isArray(args.paths) ? args.paths.map((p) => String(p).replace(/^\/+/, "")) : [];
  if (paths.length === 0 && typeof args.prefix === "string" && args.prefix.trim()) {
    const listed = await coreListPublicTree(env, { repo: target.fullRepo, branch, prefix: args.prefix });
    const textExt = /\.(kt|kts|swift|py|js|mjs|cjs|ts|tsx|jsx|json|yml|yaml|md|txt|xml|gradle|plist|toml|cs|xaml|csproj|sh|html|css|svg|c|h|cpp)$/i;
    paths = listed.files
      .filter((f) => f.size <= 350000 && (args.include_all || textExt.test(f.path)))
      .slice(0, MAX_READ_FILES)
      .map((f) => f.path);
  }
  if (paths.length === 0) {
    return { ok: false, error: "Provide paths[] (1..40) or a prefix matching readable files" };
  }
  paths = paths.slice(0, MAX_READ_FILES);

  const results = {};
  await Promise.all(
    paths.map(async (cleanPath) => {
      try {
        const fileData = await fetchFileBase64(env, target.fullRepo, cleanPath, branch);
        const text = base64ToUtf8(fileData.base64);
        results[cleanPath] = {
          ok: true,
          sha: fileData.sha,
          size: fileData.size,
          ...sliceFileContent(text, args),
        };
      } catch (err) {
        results[cleanPath] = { ok: false, error: err.message };
      }
    })
  );
  return {
    ok: true,
    read_only_public: true,
    repo: target.fullRepo,
    branch,
    count: Object.keys(results).length,
    files: results,
  };
}

async function coreSearchCode(env, args) {
  const fullRepo = validateRepo(args.repo);
  const query = typeof args.query === "string" ? args.query.trim() : "";
  if (!query) throw new Error("Missing search query");
  if (args.branch) {
    const branch = validateBranch(args.branch);
    const listed = await coreListTree(env, { repo: args.repo, branch, prefix: args.prefix || "" });
    const textExt = /\.(kt|kts|swift|py|js|ts|tsx|jsx|json|yml|yaml|md|txt|xml|gradle|plist|toml|cs|xaml|csproj|sh|html|css|svg)$/i;
    const candidates = listed.files.filter((f) => f.size <= 500000 && textExt.test(f.path)).slice(0, 35);
    const needle = args.case_sensitive ? query : query.toLowerCase();
    const matches = [];
    await Promise.all(
      candidates.map(async (f) => {
        try {
          const fileData = await fetchFileBase64(env, fullRepo, f.path, branch);
          const lines = base64ToUtf8(fileData.base64).split(/\r?\n/);
          for (let i = 0; i < lines.length; i++) {
            const hay = args.case_sensitive ? lines[i] : lines[i].toLowerCase();
            if (hay.includes(needle)) {
              matches.push({ path: f.path, line: i + 1, snippet: lines[i].trim().slice(0, 220) });
              if (matches.length >= 60) break;
            }
          }
        } catch {}
      })
    );
    return {
      ok: true,
      mode: "branch_scan",
      repo: fullRepo,
      branch,
      prefix: args.prefix || null,
      files_scanned: candidates.length,
      total_count: matches.length,
      items: matches.slice(0, 60),
    };
  }
  const q = encodeURIComponent(`${query} repo:${fullRepo}`);
  const data = await ghJson(env, `/search/code?q=${q}&per_page=${Math.min(Number(args.per_page) || 20, 50)}`);
  return {
    ok: true,
    mode: "default_branch_index",
    repo: fullRepo,
    total_count: data.total_count,
    items: (data.items || []).map((i) => ({ path: i.path, sha: i.sha, html_url: i.html_url })),
  };
}

async function coreGetCommits(env, args) {
  const fullRepo = validateRepo(args.repo);
  const branch = args.branch ? validateBranch(args.branch) : "";
  const perPage = Math.min(Math.max(Number(args.per_page) || 15, 1), 50);
  const pathQ = args.path ? `&path=${encodeURIComponent(args.path)}` : "";
  const shaQ = branch ? `&sha=${encodeURIComponent(branch)}` : "";
  const commits = await ghJson(env, `/repos/${fullRepo}/commits?per_page=${perPage}${shaQ}${pathQ}`);
  return {
    ok: true,
    repo: fullRepo,
    branch: branch || null,
    commits: commits.map((c) => ({
      sha: c.sha,
      short_sha: c.sha.slice(0, 7),
      message: (c.commit?.message || "").split("\n")[0],
      author: c.commit?.author?.name,
      date: c.commit?.author?.date,
      html_url: c.html_url,
    })),
  };
}

async function coreCompareRefs(env, args) {
  const fullRepo = validateRepo(args.repo);
  const base = encodeBranch(String(args.base));
  const head = encodeBranch(String(args.head));
  const data = await ghJson(env, `/repos/${fullRepo}/compare/${base}...${head}`);
  return {
    ok: true,
    repo: fullRepo,
    status: data.status,
    ahead_by: data.ahead_by,
    behind_by: data.behind_by,
    total_commits: data.total_commits,
    html_url: data.html_url,
    files: (data.files || []).slice(0, 50).map((f) => ({
      filename: f.filename,
      status: f.status,
      additions: f.additions,
      deletions: f.deletions,
      patch: f.patch ? f.patch.slice(0, 3000) : null,
    })),
  };
}

function applyPatches(originalText, patches, filePath) {
  let text = originalText;
  for (let i = 0; i < patches.length; i++) {
    const patch = patches[i] || {};
    if (typeof patch.search !== "string" || patch.search.length === 0) {
      throw new Error(`Invalid patch #${i + 1} for ${filePath}: missing non-empty search string`);
    }
    if (typeof patch.replace !== "string") {
      throw new Error(`Invalid patch #${i + 1} for ${filePath}: missing replace string`);
    }
    let searchStr = patch.search;
    let replaceStr = patch.replace;
    let occurrences = text.split(searchStr).length - 1;
    if (occurrences === 0 && text.includes("\r\n") && !searchStr.includes("\r\n")) {
      const crlfSearch = searchStr.replace(/\n/g, "\r\n");
      const crlfCount = text.split(crlfSearch).length - 1;
      if (crlfCount > 0) {
        searchStr = crlfSearch;
        replaceStr = replaceStr.replace(/\r?\n/g, "\r\n");
        occurrences = crlfCount;
      }
    }
    if (occurrences === 0) {
      throw new Error(`Patch #${i + 1} search block not found in ${filePath}`);
    }
    if (occurrences > 1 && patch.replace_all !== true) {
      throw new Error(
        `Patch #${i + 1} search block matched ${occurrences} times in ${filePath}; pass replace_all: true or add more context`
      );
    }
    text =
      patch.replace_all === true
        ? text.split(searchStr).join(replaceStr)
        : text.replace(searchStr, () => replaceStr);
  }
  return text;
}

async function corePushCommit(env, args) {
  const fullRepo = validateRepo(args.repo);
  const branch = validateBranch(args.branch);
  const message = typeof args.message === "string" ? args.message.trim() : "";
  const files = Array.isArray(args.files) ? args.files : [];
  if (!message) return { ok: false, error: "Missing commit message" };
  if (files.length === 0 || files.length > MAX_PUSH_FILES) {
    return { ok: false, error: `files must contain 1..${MAX_PUSH_FILES} entries` };
  }
  const patchCount = files.filter((f) => Array.isArray(f.patches) && f.patches.length > 0).length;
  if (patchCount > 20) {
    return { ok: false, error: "Too many patched files in one commit (max 20 to stay under Worker subrequest limit)" };
  }


  const ref = await ghJson(env, `/repos/${fullRepo}/git/ref/heads/${encodeBranch(branch)}`);
  const parentSha = ref.object.sha;
  const parentCommit = await ghJson(env, `/repos/${fullRepo}/git/commits/${parentSha}`);

  const treeEntries = await Promise.all(
    files.map(async (f) => {
      const cleanPath = String(f.path || "").replace(/^\/+/, "");
      if (!cleanPath || cleanPath.includes("..")) throw new Error(`Invalid file path: ${f.path}`);
      if (f.delete === true) return { path: cleanPath, mode: "100644", type: "blob", sha: null };
      let b64 = null;
      if (Array.isArray(f.patches) && f.patches.length > 0) {
        const fileData = await fetchFileBase64(env, fullRepo, cleanPath, parentSha);
        const originalText = base64ToUtf8(fileData.base64);
        const patchedText = applyPatches(originalText, f.patches, cleanPath);
        b64 = utf8ToBase64(patchedText);
      } else {
        b64 =
          typeof f.content_base64 === "string"
            ? f.content_base64
            : typeof f.content === "string"
            ? utf8ToBase64(f.content)
            : null;
      }
      if (b64 === null) throw new Error(`Missing content, content_base64, or patches[] for ${cleanPath}`);
      const blob = await ghJson(env, `/repos/${fullRepo}/git/blobs`, {
        method: "POST",
        body: { content: b64, encoding: "base64" },
      });
      return { path: cleanPath, mode: f.mode || "100644", type: "blob", sha: blob.sha };
    })
  );

  const newTree = await ghJson(env, `/repos/${fullRepo}/git/trees`, {
    method: "POST",
    body: { base_tree: parentCommit.tree.sha, tree: treeEntries },
  });
  const newCommit = await ghJson(env, `/repos/${fullRepo}/git/commits`, {
    method: "POST",
    body: { message, tree: newTree.sha, parents: [parentSha] },
  });
  await ghJson(env, `/repos/${fullRepo}/git/refs/heads/${encodeBranch(branch)}`, {
    method: "PATCH",
    body: { sha: newCommit.sha, force: false },
  });

  let runInfo = null;
  if (args.wait_for_run !== false && !message.includes("[skip ci]")) {
    await new Promise((r) => setTimeout(r, 3500));
    try {
      const runs = await ghJson(
        env,
        `/repos/${fullRepo}/actions/runs?branch=${encodeURIComponent(branch)}&per_page=5`
      );
      const match = (runs.workflow_runs || []).find((r) => r.head_sha === newCommit.sha);
      if (match) {
        runInfo = {
          id: match.id,
          run_number: match.run_number,
          status: match.status,
          conclusion: match.conclusion,
          html_url: match.html_url,
        };
      }
    } catch {}
  }

  return {
    ok: true,
    repo: fullRepo,
    branch,
    commit_sha: newCommit.sha,
    commit_url: `https://github.com/${fullRepo}/commit/${newCommit.sha}`,
    files_updated: treeEntries.map((e) => e.path),
    workflow_run: runInfo,
  };
}

async function coreCheckCi(env, args) {
  const fullRepo = validateRepo(args.repo);
  let run = null;
  if (args.run_id) {
    run = await ghJson(env, `/repos/${fullRepo}/actions/runs/${encodeURIComponent(args.run_id)}`);
  } else {
    const branch = validateBranch(args.branch);
    const runs = await ghJson(
      env,
      `/repos/${fullRepo}/actions/runs?branch=${encodeURIComponent(branch)}&per_page=10`
    );
    const list = runs.workflow_runs || [];
    run = args.commit_sha ? list.find((r) => r.head_sha.startsWith(args.commit_sha)) || list[0] : list[0];
  }
  if (!run) return { ok: false, error: "No workflow run found" };

  const jobsData = await ghJson(env, `/repos/${fullRepo}/actions/runs/${run.id}/jobs`);
  const jobs = (jobsData.jobs || []).map((j) => ({
    id: j.id,
    name: j.name,
    status: j.status,
    conclusion: j.conclusion,
    html_url: j.html_url,
  }));

  const errorLogs = {};
  if (args.include_error_logs !== false) {
    for (const j of jobs) {
      if (j.conclusion === "failure" || j.conclusion === "timed_out") {
        errorLogs[j.name] = await fetchJobErrorSnippet(env, fullRepo, j.id);
      }
    }
  }

  let release = null;
  if (args.release_tag) {
    try {
      const rel = await ghJson(
        env,
        `/repos/${fullRepo}/releases/tags/${encodeURIComponent(args.release_tag)}`
      );
      release = {
        tag_name: rel.tag_name,
        name: rel.name,
        html_url: rel.html_url,
        published_at: rel.published_at,
        assets: (rel.assets || []).map((a) => ({
          name: a.name,
          size: a.size,
          download_url: a.browser_download_url,
        })),
      };
    } catch (err) {
      release = { ok: false, error: err.message };
    }
  }

  return {
    ok: true,
    run: {
      id: run.id,
      run_number: run.run_number,
      head_sha: run.head_sha,
      status: run.status,
      conclusion: run.conclusion,
      html_url: run.html_url,
    },
    jobs,
    error_logs: errorLogs,
    release,
  };
}

async function coreListWorkflowRuns(env, args) {
  const fullRepo = validateRepo(args.repo);
  const perPage = Math.min(Math.max(Number(args.per_page) || 15, 1), 50);
  const branchQ = args.branch ? `&branch=${encodeURIComponent(validateBranch(args.branch))}` : "";
  const data = await ghJson(env, `/repos/${fullRepo}/actions/runs?per_page=${perPage}${branchQ}`);
  return {
    ok: true,
    repo: fullRepo,
    runs: (data.workflow_runs || []).map((r) => ({
      id: r.id,
      run_number: r.run_number,
      name: r.name,
      head_branch: r.head_branch,
      head_sha: r.head_sha,
      status: r.status,
      conclusion: r.conclusion,
      html_url: r.html_url,
      created_at: r.created_at,
    })),
  };
}

async function coreDispatchWorkflow(env, args) {
  const fullRepo = validateRepo(args.repo);
  const workflowId = String(args.workflow_id || "").trim();
  const ref = validateBranch(args.ref);
  if (!workflowId) throw new Error("Missing workflow_id (filename like build.yml or numeric id)");
  await ghJson(env, `/repos/${fullRepo}/actions/workflows/${encodeURIComponent(workflowId)}/dispatches`, {
    method: "POST",
    body: { ref, inputs: args.inputs || {} },
  });
  return { ok: true, repo: fullRepo, workflow_id: workflowId, ref, dispatched: true };
}

async function coreRerunFailedJobs(env, args) {
  const fullRepo = validateRepo(args.repo);
  if (!args.run_id) throw new Error("Missing run_id");
  await ghJson(env, `/repos/${fullRepo}/actions/runs/${encodeURIComponent(args.run_id)}/rerun-failed-jobs`, {
    method: "POST",
  });
  return { ok: true, repo: fullRepo, run_id: args.run_id, rerun_requested: true };
}

async function coreListReleases(env, args) {
  const fullRepo = validateRepo(args.repo);
  const perPage = Math.min(Math.max(Number(args.per_page) || 10, 1), 30);
  const rels = await ghJson(env, `/repos/${fullRepo}/releases?per_page=${perPage}`);
  return {
    ok: true,
    repo: fullRepo,
    releases: rels.map((rel) => ({
      tag_name: rel.tag_name,
      name: rel.name,
      published_at: rel.published_at,
      html_url: rel.html_url,
      assets: (rel.assets || []).map((a) => ({
        name: a.name,
        size: a.size,
        download_url: a.browser_download_url,
      })),
    })),
  };
}

async function coreListIssues(env, args) {
  const fullRepo = validateRepo(args.repo);
  const state = ["open", "closed", "all"].includes(args.state) ? args.state : "open";
  const items = await ghJson(env, `/repos/${fullRepo}/issues?state=${state}&per_page=30`);
  return {
    ok: true,
    repo: fullRepo,
    issues: items.map((i) => ({
      number: i.number,
      title: i.title,
      state: i.state,
      is_pull_request: Boolean(i.pull_request),
      html_url: i.html_url,
      updated_at: i.updated_at,
    })),
  };
}

async function coreCreateIssue(env, args) {
  const fullRepo = validateRepo(args.repo);
  const title = typeof args.title === "string" ? args.title.trim() : "";
  if (!title) throw new Error("Missing issue title");
  const created = await ghJson(env, `/repos/${fullRepo}/issues`, {
    method: "POST",
    body: {
      title,
      body: typeof args.body === "string" ? args.body : "",
      labels: Array.isArray(args.labels) ? args.labels : undefined,
    },
  });
  return { ok: true, repo: fullRepo, number: created.number, html_url: created.html_url };
}

async function coreCreatePr(env, args) {
  const fullRepo = validateRepo(args.repo);
  const title = typeof args.title === "string" ? args.title.trim() : "";
  const head = validateBranch(args.head);
  const base = validateBranch(args.base);
  if (!title) throw new Error("Missing PR title");
  const pr = await ghJson(env, `/repos/${fullRepo}/pulls`, {
    method: "POST",
    body: { title, head, base, body: typeof args.body === "string" ? args.body : "" },
  });
  return { ok: true, repo: fullRepo, number: pr.number, html_url: pr.html_url, state: pr.state };
}

// ---------------------------------------------------------------------------
// MCP Tool Definitions (19 tools)
// ---------------------------------------------------------------------------

const READ_ONLY_ANNOTATIONS = {
  readOnlyHint: true,
  destructiveHint: false,
  idempotentHint: true,
  openWorldHint: false,
};

const WRITE_NON_DESTRUCTIVE_ANNOTATIONS = {
  readOnlyHint: false,
  destructiveHint: false,
  idempotentHint: false,
  openWorldHint: false,
};

const MCP_TOOLS = [
  {
    name: "github_list_repos",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List all repositories under trisanghy (current and future).",
    inputSchema: {
      type: "object",
      properties: { per_page: { type: "number", description: "Max repos (default 50, max 100)" } },
    },
  },
  {
    name: "github_list_branches",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List all branches in a trisanghy/* repository.",
    inputSchema: {
      type: "object",
      properties: { repo: { type: "string" } },
      required: ["repo"],
    },
  },
  {
    name: "github_create_branch",
    annotations: WRITE_NON_DESTRUCTIVE_ANNOTATIONS,
    description: "Create a new branch or checkpoint/* branch from an existing branch or commit SHA.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        new_branch: { type: "string" },
        from_branch: { type: "string" },
        from_sha: { type: "string" },
      },
      required: ["repo", "new_branch"],
    },
  },
  {
    name: "github_list_tree",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List all files recursively in any trisanghy/* repo and branch (optional folder prefix). Call first instead of guessing paths.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        branch: { type: "string" },
        prefix: { type: "string" },
      },
      required: ["repo", "branch"],
    },
  },
  {
    name: "github_read_files",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "Read up to 40 files in one call by paths[] or prefix. Supports start_line/end_line or search_text+context_lines for huge files (120 KB+) and >1 MB blob fallback.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        branch: { type: "string" },
        paths: { type: "array", items: { type: "string" } },
        prefix: { type: "string" },
        start_line: { type: "number", description: "Optional 1-based start line for reading a slice of a large file." },
        end_line: { type: "number", description: "Optional 1-based end line (inclusive)." },
        search_text: { type: "string", description: "Optional text to locate inside large files and return matching snippets with line numbers." },
        context_lines: { type: "number", description: "Lines of context around each search_text match (default 12)." },
        case_sensitive: { type: "boolean" },
      },
      required: ["repo", "branch"],
    },
  },
  {
    name: "github_list_public_tree",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List all files recursively in any public GitHub repo (read-only). Pass repo as 'owner/repo' (or GitHub URL); branch defaults to the repo's default_branch.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string", description: "Public repo as 'owner/repo' or GitHub URL." },
        owner: { type: "string", description: "Optional owner if repo is passed as bare name." },
        branch: { type: "string", description: "Optional branch (defaults to repo default_branch)." },
        prefix: { type: "string", description: "Optional folder prefix filter." },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_read_public_files",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "Read up to 40 files from any public GitHub repo (read-only) by paths[] or prefix. Supports start_line/end_line or search_text+context_lines and >1 MB blob fallback.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string", description: "Public repo as 'owner/repo' or GitHub URL." },
        owner: { type: "string", description: "Optional owner if repo is passed as bare name." },
        branch: { type: "string", description: "Optional branch (defaults to repo default_branch)." },
        paths: { type: "array", items: { type: "string" } },
        prefix: { type: "string" },
        start_line: { type: "number", description: "Optional 1-based start line for reading a slice of a large file." },
        end_line: { type: "number", description: "Optional 1-based end line (inclusive)." },
        search_text: { type: "string", description: "Optional text to locate inside large files and return matching snippets with line numbers." },
        context_lines: { type: "number", description: "Lines of context around each search_text match (default 12)." },
        case_sensitive: { type: "boolean" },
        include_all: { type: "boolean" },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_search_code",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "Search for a symbol or string across a trisanghy/* repo. Pass branch (and optional prefix) to scan feature branches directly instead of default branch only.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        query: { type: "string" },
        branch: { type: "string", description: "Optional branch name to scan directly (works on tools/* feature branches)." },
        prefix: { type: "string", description: "Optional folder prefix when scanning a branch." },
        case_sensitive: { type: "boolean" },
        per_page: { type: "number" },
      },
      required: ["repo", "query"],
    },
  },
  {
    name: "github_get_commits",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List recent commits for a repo, branch, or file path.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        branch: { type: "string" },
        path: { type: "string" },
        per_page: { type: "number" },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_compare_refs",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "Compare two branches, tags, or commit SHAs and return changed files and patches.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        base: { type: "string" },
        head: { type: "string" },
      },
      required: ["repo", "base", "head"],
    },
  },
  {
    name: "github_push_commit",
    annotations: WRITE_NON_DESTRUCTIVE_ANNOTATIONS,
    description: "Create one atomic multi-file commit on any trisanghy/* repo and branch (force: false). Supports full content, content_base64, delete, or server-side patches[] for large files. Never deletes repos or branches.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        branch: { type: "string" },
        message: { type: "string" },
        files: {
          type: "array",
          items: {
            type: "object",
            properties: {
              path: { type: "string" },
              content: { type: "string", description: "Full UTF-8 file content (for new or small files)." },
              content_base64: { type: "string", description: "Full base64 file content (optional)." },
              patches: {
                type: "array",
                description: "Server-side search/replace patches applied directly on GitHub file (use for large files).",
                items: {
                  type: "object",
                  properties: {
                    search: { type: "string", description: "Exact existing snippet to match." },
                    replace: { type: "string", description: "Replacement snippet." },
                    replace_all: { type: "boolean", description: "Replace all occurrences (default false; errors if ambiguous)." },
                  },
                  required: ["search", "replace"],
                },
              },
              mode: { type: "string", description: "Git file mode, e.g. 100644 (default) or 100755 for executable scripts." },
              delete: { type: "boolean" },
            },
            required: ["path"],
          },
        },
        wait_for_run: { type: "boolean" },
      },
      required: ["repo", "branch", "message", "files"],
    },
  },
  {
    name: "github_check_ci",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "Check GitHub Actions workflow run status, per-job conclusions, automatic failure log snippets, and optional Release asset URLs.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        branch: { type: "string" },
        run_id: { type: "number" },
        commit_sha: { type: "string" },
        release_tag: { type: "string" },
        include_error_logs: { type: "boolean" },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_list_workflow_runs",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List recent GitHub Actions workflow runs for a repo or branch.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        branch: { type: "string" },
        per_page: { type: "number" },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_dispatch_workflow",
    annotations: WRITE_NON_DESTRUCTIVE_ANNOTATIONS,
    description: "Trigger a workflow_dispatch GitHub Actions workflow on a given branch.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        workflow_id: { type: "string" },
        ref: { type: "string" },
        inputs: { type: "object" },
      },
      required: ["repo", "workflow_id", "ref"],
    },
  },
  {
    name: "github_rerun_failed_jobs",
    annotations: WRITE_NON_DESTRUCTIVE_ANNOTATIONS,
    description: "Re-run only failed jobs on a specific GitHub Actions workflow run.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        run_id: { type: "number" },
      },
      required: ["repo", "run_id"],
    },
  },
  {
    name: "github_list_releases",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List recent releases and direct asset download URLs (APK, IPA, DMG, EXE, etc.).",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        per_page: { type: "number" },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_list_issues",
    annotations: READ_ONLY_ANNOTATIONS,
    description: "List open, closed, or all issues and pull requests in a repo.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        state: { type: "string", enum: ["open", "closed", "all"] },
      },
      required: ["repo"],
    },
  },
  {
    name: "github_create_issue",
    annotations: WRITE_NON_DESTRUCTIVE_ANNOTATIONS,
    description: "Create a new issue in a trisanghy/* repository.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        title: { type: "string" },
        body: { type: "string" },
        labels: { type: "array", items: { type: "string" } },
      },
      required: ["repo", "title"],
    },
  },
  {
    name: "github_create_pr",
    annotations: WRITE_NON_DESTRUCTIVE_ANNOTATIONS,
    description: "Create a pull request from head branch to base branch in a trisanghy/* repository.",
    inputSchema: {
      type: "object",
      properties: {
        repo: { type: "string" },
        title: { type: "string" },
        head: { type: "string" },
        base: { type: "string" },
        body: { type: "string" },
      },
      required: ["repo", "title", "head", "base"],
    },
  },
];

const TOOL_HANDLERS = {
  github_list_repos: coreListRepos,
  github_list_branches: coreListBranches,
  github_create_branch: coreCreateBranch,
  github_list_tree: coreListTree,
  github_read_files: coreReadFiles,
  github_list_public_tree: coreListPublicTree,
  github_read_public_files: coreReadPublicFiles,
  github_search_code: coreSearchCode,
  github_get_commits: coreGetCommits,
  github_compare_refs: coreCompareRefs,
  github_push_commit: corePushCommit,
  github_check_ci: coreCheckCi,
  github_list_workflow_runs: coreListWorkflowRuns,
  github_dispatch_workflow: coreDispatchWorkflow,
  github_rerun_failed_jobs: coreRerunFailedJobs,
  github_list_releases: coreListReleases,
  github_list_issues: coreListIssues,
  github_create_issue: coreCreateIssue,
  github_create_pr: coreCreatePr,
};

async function handleMcpRpc(env, rpc, serverName = "trisanghy-github-mcp") {
  if (!rpc || rpc.jsonrpc !== "2.0" || !rpc.method) {
    return { jsonrpc: "2.0", id: rpc?.id ?? null, error: { code: -32600, message: "Invalid Request" } };
  }
  const { id, method, params } = rpc;
  if (method.startsWith("notifications/")) return null;

  try {
    if (method === "initialize") {
      const requested = params?.protocolVersion;
      const SUPPORTED_MCP = ["2024-11-05", "2025-03-26", "2025-06-18", "2025-11-25"];
      const protocolVersion = SUPPORTED_MCP.includes(requested) ? requested : "2025-03-26";
      return {
        jsonrpc: "2.0",
        id,
        result: {
          protocolVersion,
          capabilities: { tools: {} },
          serverInfo: { name: serverName, version: "2.4.0" },
        },
      };
    }
    if (method === "ping") return { jsonrpc: "2.0", id, result: {} };
    if (method === "tools/list") return { jsonrpc: "2.0", id, result: { tools: MCP_TOOLS } };
    if (method === "tools/call") {
      const handler = TOOL_HANDLERS[params?.name];
      if (!handler) {
        return { jsonrpc: "2.0", id, error: { code: -32601, message: `Unknown tool: ${params?.name}` } };
      }
      const result = await handler(env, params?.arguments || {});
      return {
        jsonrpc: "2.0",
        id,
        result: {
          content: [{ type: "text", text: JSON.stringify(result, null, 2) }],
          isError: result.ok === false,
        },
      };
    }
    return { jsonrpc: "2.0", id, error: { code: -32601, message: `Method not found: ${method}` } };
  } catch (err) {
    return {
      jsonrpc: "2.0",
      id,
      result: {
        content: [{ type: "text", text: JSON.stringify({ ok: false, error: err.message || "Internal error" }) }],
        isError: true,
      },
    };
  }
}

const UPLOAD_HTML = `<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8" /><meta name="viewport" content="width=device-width,initial-scale=1" />
<title>GitHub Atomic Bundle Upload</title>
<style>
  body { background:#0f1115; color:#e6e8ee; font-family:system-ui,-apple-system,sans-serif; margin:0; padding:24px; }
  .card { max-width:560px; margin:0 auto; background:#171a21; border:1px solid #2b313e; border-radius:12px; padding:20px; }
  h1 { font-size:18px; margin:0 0 14px; }
  label { display:block; font-size:13px; color:#9aa4b2; margin:12px 0 6px; }
  input[type=password], input[type=file] { width:100%; box-sizing:border-box; padding:10px; border-radius:8px; border:1px solid #303746; background:#0f1115; color:#e6e8ee; }
  button { margin-top:16px; width:100%; padding:11px; border:0; border-radius:8px; background:#2ea043; color:#fff; font-weight:600; font-size:14px; cursor:pointer; }
  button:disabled { opacity:0.6; }
  pre { margin-top:14px; background:#0b0d11; border:1px solid #252b36; border-radius:8px; padding:12px; font-size:12px; overflow:auto; max-height:320px; white-space:pre-wrap; word-break:break-word; }
</style>
</head>
<body>
<div class="card">
  <h1>GitHub Atomic Bundle Push (trisanghy/*)</h1>
  <label for="key">X-Proxy-Key</label>
  <input id="key" type="password" placeholder="Enter proxy key" />
  <label for="file">Bundle JSON file ({ repo, branch, message, files[] })</label>
  <input id="file" type="file" accept=".json,application/json" />
  <button id="btn">Push Atomic Commit</button>
  <pre id="out">Ready.</pre>
</div>
<script>
const btn = document.getElementById('btn');
const out = document.getElementById('out');
btn.onclick = async () => {
  const key = document.getElementById('key').value.trim();
  const file = document.getElementById('file').files[0];
  if (!key) { out.textContent = 'Missing X-Proxy-Key'; return; }
  if (!file) { out.textContent = 'Please select a bundle JSON file'; return; }
  btn.disabled = true; out.textContent = 'Uploading...';
  try {
    const text = await file.text();
    const res = await fetch('/push', { method: 'POST', headers: { 'Content-Type': 'application/json', 'X-Proxy-Key': key }, body: text });
    out.textContent = 'HTTP ' + res.status + '\\n' + (await res.text());
  } catch (e) { out.textContent = 'Error: ' + e.message; }
  finally { btn.disabled = false; }
};
</script>
</body>
</html>`;

export default {
  async fetch(request, env) {
    const url = new URL(request.url);
    const path = url.pathname.replace(/\/+$/, "") || "/";

    if (request.method === "OPTIONS") return new Response(null, { status: 204, headers: CORS_HEADERS });

    if (request.method === "GET" && (path === "/" || path === "/health")) {
      return jsonResp({
        ok: true,
        service: "github-atomic-proxy",
        version: "2.4.0",
        mcp: true,
        mcp_tools_count: MCP_TOOLS.length,
        features: ["server_side_patches", "crlf_safe_patches", "line_slice_read", "branch_code_search", "private_repos", "public_repo_read", "mcp_annotations"],
        mcp_tools: MCP_TOOLS.map((t) => t.name),
        allowed_owner: ALLOWED_OWNER,
        configured: { github_pat: Boolean(env.GITHUB_PAT), proxy_secret: Boolean(env.PROXY_SECRET) },
      });
    }

    if (request.method === "GET" && path === "/upload") return htmlResp(UPLOAD_HTML);

    if (path === "/mcp" || path === "/g") {
      const serverName = path === "/g" ? "g" : "trisanghy-github-mcp";
      if (request.method === "GET") return jsonResp({ ok: false, error: `Use POST ${path}` }, 405);
      if (request.method === "DELETE") return new Response(null, { status: 204, headers: CORS_HEADERS });
      if (request.method !== "POST") return jsonResp({ ok: false, error: "Method not allowed" }, 405);
      if (!env.GITHUB_PAT || !env.PROXY_SECRET) return jsonResp({ ok: false, error: "Worker secrets not configured" }, 500);
      if (!timingSafeEqual(extractAuthKey(request, url), env.PROXY_SECRET)) {
        return jsonResp({ ok: false, error: "Unauthorized" }, 401);
      }
      let payload;
      try {
        payload = await request.json();
      } catch {
        return jsonResp({ jsonrpc: "2.0", id: null, error: { code: -32700, message: "Parse error" } }, 400);
      }
      if (Array.isArray(payload)) {
        const responses = [];
        for (const msg of payload) {
          const r = await handleMcpRpc(env, msg, serverName);
          if (r !== null) responses.push(r);
        }
        return responses.length === 0 ? new Response(null, { status: 202, headers: CORS_HEADERS }) : jsonResp(responses, 200);
      }
      const response = await handleMcpRpc(env, payload, serverName);
      return response === null ? new Response(null, { status: 202, headers: CORS_HEADERS }) : jsonResp(response, 200);
    }

    if (request.method !== "POST") return jsonResp({ ok: false, error: "Method not allowed" }, 405);
    if (!env.GITHUB_PAT || !env.PROXY_SECRET) return jsonResp({ ok: false, error: "Worker secrets not configured" }, 500);
    if (!timingSafeEqual(extractAuthKey(request, url), env.PROXY_SECRET)) {
      return jsonResp({ ok: false, error: "Unauthorized" }, 401);
    }

    let body;
    try {
      body = await request.json();
    } catch {
      return jsonResp({ ok: false, error: "Invalid JSON body" }, 400);
    }

    try {
      if (path === "/tree") return jsonResp(await coreListTree(env, body));
      if (path === "/read") return jsonResp(await coreReadFiles(env, body));
      if (path === "/push") return jsonResp(await corePushCommit(env, body));
      if (path === "/ci") return jsonResp(await coreCheckCi(env, body));
      return jsonResp({ ok: false, error: `Unknown route: ${path}` }, 404);
    } catch (err) {
      return jsonResp({ ok: false, error: err.message || "Internal error", details: err.details || undefined }, err.status || 500);
    }
  },
};