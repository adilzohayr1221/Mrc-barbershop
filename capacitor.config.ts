import type { CapacitorConfig } from '@capacitor/cli';

const config: CapacitorConfig = {
  appId: 'com.mrc.barbershop',
  appName: 'MRC Barbershop',
  webDir: 'public',
  backgroundColor: '#faf6ea',
  server: {
    url: 'https://mrc-barbershop-mrc-0043.vercel.app/customer',
    cleartext: false,
    // Refresh-in-place (owner, 2026-11-09): without an allowNavigation
    // entry, Capacitor's navigation policy only treats URLs that start
    // with the full server URL (path included) as in-app; any top-level
    // navigation outside that one path prefix (e.g. a reload after the
    // app leaves /customer/*, or a link to the alias host) was cancelled
    // and handed to Safari. Allowing both production hosts keeps every
    // same-host navigation (and reload) inside the WebView.
    allowNavigation: ['mrc-barbershop-mrc-0043.vercel.app', 'mrc-barbershop.vercel.app'],
  },
  ios: {
    contentInset: 'automatic',
  },
  android: {
    allowMixedContent: false,
  },
  plugins: {
    SplashScreen: {
      launchShowDuration: 2000,
      backgroundColor: '#faf6ea',
    },
    StatusBar: {
      style: 'light',
    },
  },
};

export default config;
