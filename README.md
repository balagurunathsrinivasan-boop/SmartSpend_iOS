# SmartSpend iOS

SmartSpend iOS is a native SwiftUI family expense tracker that shares the same Supabase backend as the Android app.

## Open in Xcode

Open:

```text
SmartSpend.xcodeproj
```

Select the `SmartSpend` scheme, choose an iPhone simulator, and press Run.

## Included Features

- Supabase email OTP sign in and sign up
- "I already have OTP" invite flow
- Individual tracking as the default mode after login
- Family tracking with create family, invited members, and role assignment
- Shared family expense sync through Supabase REST tables
- Offline local cache
- Secure session storage in iOS Keychain
- Add, edit, and delete expenses and income
- Balance edit and reset
- Category add/delete with SF Symbol icons
- Category budgets with alert percentage
- Reports by person, week, bi-weekly period, month, category, and highest spend
- Export reports as Excel-compatible CSV or PDF

## Supabase Config

The app reads Supabase values from:

```text
Config/SmartSpend.xcconfig
```

Only use the Supabase publishable/anon key in the iOS app. Never place the `service_role` key in a mobile app.

## Local Verification

The project has been verified with:

```bash
xcodebuild -list -project SmartSpend.xcodeproj
xcodebuild -project SmartSpend.xcodeproj -scheme SmartSpend -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath ../build build
xcodebuild -project SmartSpend.xcodeproj -scheme SmartSpend -configuration Debug -destination 'generic/platform=iOS Simulator' -derivedDataPath ../build build-for-testing
```

Full live simulator launch should be done from Xcode.

