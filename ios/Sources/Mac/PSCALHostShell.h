// Copyright 2026 Mike Miller
// SPDX-License-Identifier: Apache-2.0
//
// A program of the Mac itself on a real terminal, outside the VM and its kernel.

#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

@interface PSCALHostShell : NSObject

@property (nonatomic, readonly) pid_t pid;

/// The user's login shell, and what a terminal gives it to start with. Nothing of the app's own
/// environment is in that: it is cut down to suit the VM.
@property (class, nonatomic, readonly) NSString *loginShell;
@property (class, nonatomic, readonly) NSDictionary<NSString *, NSString *> *loginEnvironment;

/// `output` is called on the shell's own queue, `ended` on the main queue, with a shell's status:
/// 128 + N after signal N.
/// Returns nil, with the reason in errno, when the program cannot be started.
- (nullable instancetype)initWithArguments:(NSArray<NSString *> *)arguments
                               environment:(NSDictionary<NSString *, NSString *> *)environment
                                 directory:(NSString *)directory
                                   columns:(int)columns
                                      rows:(int)rows
                                    output:(void (^)(NSData *data))output
                                     ended:(void (^)(int status))ended;
- (instancetype)init NS_UNAVAILABLE;

- (void)write:(NSData *)data;
- (void)setColumns:(int)columns rows:(int)rows;
/// While paused nothing is read, so the program waits once the terminal is full.
- (void)setPaused:(BOOL)paused;
/// Hangs up, as closing a terminal's window does.
- (void)close;

@end

NS_ASSUME_NONNULL_END
