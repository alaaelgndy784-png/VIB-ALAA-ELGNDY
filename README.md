# Wallet Lab — independent training simulator

This standalone branch contains a simulated wallet with fictitious training accounts and virtual points. It has no connection to real financial services, no real payment capability, no provider branding, no notifications or receipt export, and no Android Internet permission. All session data resets when the app restarts. The APK is a test build, not a banking app. This branch must not be merged into the separate VIB Sales app project.

Version 1.0.1 adds the user's selected original red-and-white wallet icon. The Android launcher label and persistent in-app training notices are unchanged.

Version 1.0.2 adds an optional Egyptian mobile number and opens the system SMS composer with a fixed test-only disclaimer. There is no automatic SMS sending, payment confirmation, or SMS/Internet permission. All payment amounts remain fictitious training points.

Version 1.0.3 includes the exact number of simulated training points in the test-only SMS. The fixed message explicitly denies any real transfer, confirmed receipt, or financial transaction.

Version 1.0.4 displays simulated amounts in جنيه, grouped in thousands, and uses a 100,000 training balance. The SMS starts with a training-only warning, labels the amount as a simulation, and explicitly denies the existence of a real transaction or payment receipt. Phone numbers are used only in the locally confirmed SMS composer.
