#ifndef MAC_FULL_BRIDGE_H
#define MAC_FULL_BRIDGE_H

#include <libproc.h>
#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOCFPlugIn.h>
#include <IOKit/storage/IOStorageDeviceCharacteristics.h>

// NVMe SMART Log (512 bytes, NVMe 1.4 spec — adapted from exelban/Stats MIT)
struct nvme_smart_log {
    uint8_t  critical_warning;
    uint8_t  temperature[2];
    uint8_t  avail_spare;
    uint8_t  spare_thresh;
    uint8_t  percent_used;
    uint8_t  rsvd6[26];
    uint8_t  data_units_read[16];
    uint8_t  data_units_written[16];
    uint8_t  host_reads[16];
    uint8_t  host_writes[16];
    uint8_t  ctrl_busy_time[16];
    uint32_t power_cycles[4];
    uint32_t power_on_hours[4];
    uint32_t unsafe_shutdowns[4];
    uint32_t media_errors[4];
    uint8_t  num_err_log_entries[16];
    uint32_t warning_temp_time;
    uint32_t critical_comp_time;
    uint16_t temp_sensor[8];
    uint32_t thm_temp1_trans_count;
    uint32_t thm_temp2_trans_count;
    uint32_t thm_temp1_total_time;
    uint32_t thm_temp2_total_time;
    uint8_t  rsvd232[280];
};

typedef struct IONVMeSMARTInterface {
    IUNKNOWN_C_GUTS;
    uint16_t version;
    uint16_t revision;
    IOReturn (*SMARTReadData)(void *interface, struct nvme_smart_log *NVMeSMARTData);
} IONVMeSMARTInterface;

// Apple IOReport C API (links via -lIOReport on macOS 13+ arm64 & x86_64)
typedef struct IOReportSubscriptionRef *IOReportSubscriptionRef;

extern CFDictionaryRef IOReportCopyChannelsInGroup(CFStringRef a, CFStringRef b, uint64_t c, uint64_t d, uint64_t e);
extern void IOReportMergeChannels(CFDictionaryRef a, CFDictionaryRef b, CFTypeRef unused);
extern IOReportSubscriptionRef IOReportCreateSubscription(void *a, CFMutableDictionaryRef b, CFMutableDictionaryRef *c, uint64_t d, CFTypeRef e);
extern CFDictionaryRef IOReportCreateSamples(IOReportSubscriptionRef a, CFMutableDictionaryRef b, CFTypeRef c);
extern CFDictionaryRef IOReportCreateSamplesDelta(CFDictionaryRef a, CFDictionaryRef b, CFTypeRef c);
extern CFStringRef IOReportChannelGetGroup(CFDictionaryRef a);
extern CFStringRef IOReportChannelGetSubGroup(CFDictionaryRef a);
extern CFStringRef IOReportChannelGetChannelName(CFDictionaryRef a);
extern CFStringRef IOReportChannelGetUnitLabel(CFDictionaryRef a);
extern int32_t IOReportStateGetCount(CFDictionaryRef a);
extern CFStringRef IOReportStateGetNameForIndex(CFDictionaryRef a, int32_t b);
extern int64_t IOReportStateGetResidency(CFDictionaryRef a, int32_t b);
extern int64_t IOReportSimpleGetIntegerValue(CFDictionaryRef a, int32_t b);

#endif
