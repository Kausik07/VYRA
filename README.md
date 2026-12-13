<img src="Docs/VYRA.png" width="104" alt="VYRA icon">

# VYRA for macOS

VYRA is an independent SwiftUI dashboard for Fitbit Air. Explore sleep stages, daily activity, heart rate and recovery trends on a Mac. Start with the built-in sample data, import a local CSV, or connect Google Health for a 30-day view.

![VYRA dashboard showing sample readings](Docs/dashboard.png)

## Build and run

Use macOS with a current Xcode or Apple Command Line Tools installation. The initial build was tested on Apple silicon with Swift 6.4 in Swift 5 language mode. The build uses Apple frameworks without third-party packages.

```sh
./build.sh
open .build/VYRA.app
```

Run the offline tests with `./build.sh test`. They use synthetic readings and simulated Google responses. Builds are signed locally for development.

## Choose a data source

- **Sample data** appears by default before connecting. Try the [example CSV](Docs/example.csv) under Data sources → Import local CSV. Blank fields represent missing values.
- **Google Health** syncs up to 30 days of Fitbit and Pixel wearable readings when VYRA opens. Individual metrics depend on device support, recorded data and permissions. Other Google wearables on the same account can contribute readings.
- **Live pulse** uses the Bluetooth Heart Rate Service. On a configured Air, enable heart rate sharing in Google Health, then select your sensor in VYRA. Live HRV requires beat intervals from the sensor. This mode does not download history.

## Connect Google Health

1. Create your own Google Cloud project and enable the Google Health API. Follow [Google's setup guide](https://developers.google.com/health/setup) for consent and permissions.
2. Choose **Desktop app** when creating the OAuth client. VYRA uses [Google's installed application flow](https://developers.google.com/identity/protocols/oauth2/native-app) with PKCE and a local loopback redirect. External projects in Testing require a test user and renewed consent after seven days.
3. In VYRA, choose **Connect Fitbit Air**. Use **Copy four scopes** to configure read-only access to activity and fitness, health metrics and measurements, sleep, and irregular rhythm notifications. Keep your downloaded client JSON outside the repository.
4. Choose the JSON locally and approve access in your browser. Sync the tracker with Google Health on your phone first. Open Fitbit Air in VYRA to review sync status.

VYRA stores the refresh token and desktop client in the macOS login Keychain. Rebuilding may trigger a Keychain prompt. **Data sources → Disconnect** removes the saved sign-in from this Mac. To revoke access with Google, use [Google Account connections](https://myaccount.google.com/connections). Readings, journal notes and manual Healthspan entries stay in memory for the session. The step goal is stored in local preferences.

## Understanding the scores

Sleep performance uses an eight-hour target. VYRA estimates recovery from sleep, HRV and resting pulse relative to recent readings. Strain uses active minutes. These are experimental wellness estimates. WHOOP Age and Pace of Aging are manual fields. Stress is self-reported. Do not use VYRA for diagnosis or treatment.

## Contributing safely

Use synthetic data for tests, bug reports and screenshots. Never upload OAuth files, account identifiers, tokens, personal readings or logs containing them. Review staged changes before committing. Contributions should include a test for changes to data handling.

## License and acknowledgments

[MIT](LICENSE). The visual design draws on [NOOP](https://github.com/app-noop/noop) ([license notice](Docs/NOOP-LICENSE)) and WHOOP's public interface. [Pebble](https://github.com/medpar/pebble) informed the Bluetooth interoperability research. VYRA is independent of Google, Fitbit and WHOOP. Their trademarks belong to their respective owners.
