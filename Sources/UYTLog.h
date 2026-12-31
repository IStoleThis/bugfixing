
#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

#ifdef __cplusplus
extern "C" {
#endif

void UYTLogInstall(void);

void UYTDebugInfo(NSString *format, ...) __attribute__((format(NSString, 1, 2)));
void UYTDebugWarn(NSString *format, ...) __attribute__((format(NSString, 1, 2)));
void UYTDebugErr(NSString *format, ...) __attribute__((format(NSString, 1, 2)));

void UYTDebugCaptureLine(NSString *raw);

NSUInteger UYTDebugLineCount(void);
NSUInteger UYTDebugErrorCount(void);
NSString *UYTDebugErrors(void);
NSString *UYTDebugLogText(NSUInteger lastLines);
NSString *UYTDebugFullReport(void);

// Defined in uYouPlusCastingDiagnostics.xm: the cast timeline and the tail of the Cast SDK log, for the report ("" when off).
NSString *UYTCastReportSection(void);

// Defined in HideShortsCells.xm: the Shorts filter's switches and counters, for the report.
NSString *UYTShortsReportSection(void);

// Defined in MiniplayerAssist.xm: what the miniplayer's expand chain did when it was tapped, for the report.
NSString *UYTMiniplayerReportSection(void);

// Defined in uYouPlusBlankComments.xm: what happened after taps in the comments, for the report.
NSString *UYTCommentsReportSection(void);

#ifdef __cplusplus
}
#endif

NS_ASSUME_NONNULL_END