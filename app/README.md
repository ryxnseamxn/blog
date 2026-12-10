# Welcome to your Expo app 👋

This is an [Expo](https://expo.dev) project created with [`create-expo-app`](https://www.npmjs.com/package/create-expo-app).

## Running and deploying

Local dev (`docker compose`) and deployment (`./deploy.zsh`, Railway) are run from the repo root. See the root README.

## Friendsgiving

Guests open `/friendsgiving/<gatheringId>` to claim dishes. Hosts manage gatherings from **Admin** in the drawer (`/admin`). If the API sets `Admin:ApiKey`, the admin screen asks for that key and remembers it on the device.

## Get started

1. Install dependencies

   ```bash
   npm install
   ```

2. Start the app

   ```bash
   npx expo start
   ```

In the output, you'll find options to open the app in a

- [development build](https://docs.expo.dev/develop/development-builds/introduction/)
- [Android emulator](https://docs.expo.dev/workflow/android-studio-emulator/)
- [iOS simulator](https://docs.expo.dev/workflow/ios-simulator/)
- [Expo Go](https://expo.dev/go), a limited sandbox for trying out app development with Expo

You can start developing by editing the files inside the **src/app** directory. This project uses [file-based routing](https://docs.expo.dev/router/introduction).

### Other setup steps

- To set up ESLint for linting, run `npx expo lint`, or follow our guide on ["Using ESLint and Prettier"](https://docs.expo.dev/guides/using-eslint/)
- If you'd like to set up unit testing, follow our guide on ["Unit Testing with Jest"](https://docs.expo.dev/develop/unit-testing/)
- Learn more about the TypeScript setup in this template in our guide on ["Using TypeScript"](https://docs.expo.dev/guides/typescript/)

## Feature flags

Routes are gated behind feature flags defined in `src/config/feature-flags.ts`.

- Flags are keyed 1:1 by screen route path (e.g., `/about`).
- Defaults to **off** in production; missing keys are treated as off.
- In development (`__DEV__`), every flag returns **true**, so you can work without toggling flags.
- When a route is disabled, it is hidden from navigation and redirects to `/`.

To flip a flag in production, just update the value and ship via EAS Update (no store rebuild required):

```bash
npx eas update --branch production
```

Run the flag/route 1:1 mapping check (also part of lint):

```bash
npm run check:flags
```

## Learn more

To learn more about developing your project with Expo, look at the following resources:

- [Expo documentation](https://docs.expo.dev/): Learn fundamentals, or go into advanced topics with our [guides](https://docs.expo.dev/guides).
- [Learn Expo tutorial](https://docs.expo.dev/tutorial/introduction/): Follow a step-by-step tutorial where you'll create a project that runs on Android, iOS, and the web.

## Join the community

Join our community of developers creating universal apps.

- [Expo on GitHub](https://github.com/expo/expo): View our open source platform and contribute.
- [Discord community](https://chat.expo.dev): Chat with Expo users and ask questions.
