import type { Metadata, Viewport } from "next";
import { Barlow_Condensed, Golos_Text } from "next/font/google";
import { Providers } from "@/components/layout/Providers";
import "./globals.css";

const golosText = Golos_Text({
  subsets: ["latin", "latin-ext"],
  weight: ["400", "500", "600", "700"],
  variable: "--font-golos",
  display: "swap",
});

const barlowCondensed = Barlow_Condensed({
  subsets: ["latin", "latin-ext"],
  weight: ["600", "700", "800"],
  variable: "--font-barlow",
  display: "swap",
});

export const metadata: Metadata = {
  title: {
    default: "Abonman — Halı Saha Kadrosu",
    template: "%s · Abonman",
  },
  description:
    "Haftalık halı saha kadro, yedek sırası, dengeli takım kurma, oyuncu kartları ve sezon istatistikleri.",
  applicationName: "Abonman",
  manifest: "/manifest.webmanifest",
  appleWebApp: {
    capable: true,
    statusBarStyle: "black-translucent",
    title: "Abonman",
  },
  formatDetection: {
    telephone: false,
  },
  icons: {
    icon: [
      { url: "/icons/icon.svg", type: "image/svg+xml" },
      { url: "/icons/icon-192.png", sizes: "192x192", type: "image/png" },
      { url: "/icons/icon-512.png", sizes: "512x512", type: "image/png" },
    ],
    apple: [
      {
        url: "/icons/apple-touch-icon.png",
        sizes: "180x180",
        type: "image/png",
      },
    ],
  },
};

export const viewport: Viewport = {
  width: "device-width",
  initialScale: 1,
  viewportFit: "cover",
  interactiveWidget: "resizes-content",
  themeColor: [
    { media: "(prefers-color-scheme: dark)", color: "#0B0F0D" },
    { media: "(prefers-color-scheme: light)", color: "#F5F6F2" },
  ],
};

// Synchronously restore saved theme before first paint to prevent dark/light FOUC
const THEME_INIT_SCRIPT = `(function(){try{var t=localStorage.getItem("abonman-theme");if(t==="light"){document.documentElement.dataset.theme="light";var m=document.createElement("meta");m.name="theme-color";m.dataset.dynamicTheme="true";m.content="#F5F6F2";document.head.appendChild(m);}}catch(e){}})();`;

export default function RootLayout({
  children,
}: Readonly<{
  children: React.ReactNode;
}>) {
  return (
    <html
      lang="tr"
      suppressHydrationWarning
      className={`${golosText.variable} ${barlowCondensed.variable}`}
    >
      <head>
        <script dangerouslySetInnerHTML={{ __html: THEME_INIT_SCRIPT }} />
      </head>
      <body className="min-h-[100dvh] bg-ground text-ink antialiased">
        <Providers>{children}</Providers>
      </body>
    </html>
  );
}
