import "@teamofsilicons/silicon-ui/styles.css";
import "./globals.css";
import type { Metadata, Viewport } from "next";
import localFont from "next/font/local";
import type { ReactNode } from "react";
import { SITE_URL } from "@/lib/config";
import { THEME_SCRIPT } from "@/lib/theme-script";

// Allo, exactly as Silicon Accounts ships it (accounts-1.0.1); Silicon UI's styles.css reads
// --font-allo and sets ROND 20 on every element.
const allo = localFont({
  src: [{ path: "./fonts/AlloVariable.woff2", weight: "100 900", style: "normal" }],
  variable: "--font-allo",
  display: "swap",
  preload: true,
});

const description =
  "A screensaver for AI agents. Keep your Mac awake, see live sessions across six animated faces, and answer questions from your phone.";
const preview = {
  url: "/silicon-mode.png", width: 1200, height: 630,
  alt: "The Bounce face with Claude Code, Codex, Antigravity, and Silicon glowing around a green CRT clock.",
};

export const metadata: Metadata = {
  metadataBase: new URL(SITE_URL),
  title: { default: "Silicon Mode — A screensaver for your AI agents", template: "%s · Silicon Mode" },
  description,
  applicationName: "Silicon Mode",
  icons: { icon: [{ url: "/icon.svg", type: "image/svg+xml" }] },
  openGraph: { title: "Silicon Mode", description, url: SITE_URL, siteName: "Silicon Mode", type: "website", images: [preview] },
  twitter: { card: "summary_large_image", title: "Silicon Mode", description, images: [preview] },
  robots: { index: true, follow: true },
};

export const viewport: Viewport = {
  themeColor: [
    { media: "(prefers-color-scheme: light)", color: "#fcfcfc" },
    { media: "(prefers-color-scheme: dark)", color: "#141414" },
  ],
  colorScheme: "light dark",
  width: "device-width",
  initialScale: 1,
};

export default function RootLayout({ children }: { children: ReactNode }) {
  return (
    <html lang="en" data-theme="light" data-corners="squircle" className={allo.variable} suppressHydrationWarning>
      <head>
        <script dangerouslySetInnerHTML={{ __html: THEME_SCRIPT }} />
      </head>
      <body>{children}</body>
    </html>
  );
}
