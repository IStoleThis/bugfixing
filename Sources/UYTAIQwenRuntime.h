#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface UYTAIQwenRuntime : NSObject
@property (nonatomic, readonly, getter=isLoaded) BOOL loaded;
+ (instancetype)sharedRuntime;
- (BOOL)loadModelAtPath:(NSString *)path
    visionProjectorPath:(NSString *)projectorPath
                  error:(NSError * _Nullable * _Nullable)error;
- (void)unloadModel;
- (void)generateReplyForPrompt:(NSString *)prompt
                     imageData:(nullable NSData *)imageData
                    completion:(void (^)(NSString * _Nullable reply, NSError * _Nullable error))completion;
@end

NS_ASSUME_NONNULL_END
