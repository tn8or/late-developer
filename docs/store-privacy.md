# Privacy answers in the stores

What to answer in App Store Connect and Play Console once a version can send the anonymous statistics. The answers must match the [privacy policy](https://latedeveloper.dk/privacy/), `shared-tests/statistics.json` and `shared-tests/errors.json`. Until then the answer in both is that no data is collected.

The totals leave the device and are kept, so we declare them, even though nobody can be recognised in them. Asking first doesn't change that. Google leaves out data that is fully anonymous, so it could be argued there, but declaring it is the safe answer.

Written in December 2026 without access to the forms themselves. Check the wording when filling them in.

## App Store (iPhone, iPad and Mac)

[Apple's definitions](https://developer.apple.com/app-store/app-privacy-details/)

| Question | Answer |
| --- | --- |
| Do you collect data from this app? | Yes |
| Data type | Usage Data: Product Interaction |
| Used for | Analytics |
| Data type | Diagnostics: Other Diagnostic Data, for the errors people send themselves |
| Used for | App Functionality |
| Linked to the user? | No |
| Used for tracking? | No |
| Privacy policy | https://latedeveloper.dk/privacy/ |

The app's `PrivacyInfo.xcprivacy` must say the same: `NSPrivacyCollectedDataTypeProductInteraction` for `NSPrivacyCollectedDataTypePurposeAnalytics`, and `NSPrivacyCollectedDataTypeOtherDiagnosticData` for `NSPrivacyCollectedDataTypePurposeAppFunctionality`. Both not linked and no tracking.

The IP address is not declared, because it isn't kept after the request.

The summary of the photo library that test builds can send (LATE-83) is not declared, here or in `PrivacyInfo.xcprivacy`. It must be gone before the first review (LATE-84).

## Google Play

[Google's definitions](https://support.google.com/googleplay/android-developer/answer/10787469)

| Question | Answer |
| --- | --- |
| Does your app collect or share any of the required user data types? | Yes |
| Is all of the user data collected by your app encrypted in transit? | Yes |
| Can users request that their data is deleted? | Google also accepts data that is made anonymous within 90 days. Ours is from the start, so choose that if the form offers it, otherwise no |
| Data type | App activity: App interactions. Once Android can send errors (LATE-191) also App info and performance: Diagnostics, for App functionality. Those are deleted after 90 days at most |
| Collected or shared? | Collected. Not shared: Cloudflare stores it for us |
| Processed ephemerally? | No, the totals are kept |
| Required or optional? | Optional |
| Why? | Analytics |
| Privacy policy | https://latedeveloper.dk/privacy/ |
