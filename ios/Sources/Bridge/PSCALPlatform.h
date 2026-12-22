#pragma once

// What the runtime bridge needs from the app it runs in. PSCALPlatformUIKit.mm answers on iOS,
// PSCALPlatformAppKit.mm in the Mac app.

#ifdef __cplusplus
extern "C" {
#endif

/// The folder that holds Documents, which is the virtual root (/): the app's container on iOS
/// and in a sandboxed Mac app, and a folder of the app's own in a Mac app without the sandbox,
/// where the home folder and its Documents are the user's. Never NULL.
const char *PSCALPlatformContainerRoot(void);

/// The grid a terminal starts with before a view has measured one.
void PSCALPlatformDefaultWindowSize(int *columns, int *rows);

#ifdef __cplusplus
}
#endif
