import type { Metadata } from "next";
import Link from "next/link";
import { ArrowRight, Check, Download } from "lucide-react";
import { ButtonLink } from "@teamofsilicons/silicon-ui/button-link";
import { SiteHeader } from "@/components/SiteHeader";
import { SiteFooter } from "@/components/SiteFooter";
import { LogoMark } from "@/components/Logo";
import styles from "./download.module.css";

import { FILE, SHA256, SIZE, VERSION } from "@/lib/mac-release";

export const metadata: Metadata = {
  title: "Download for Mac",
  description: "Download Silicon Mode for macOS — signed and notarized by Apple.",
};

export default function DownloadPage() {
  return (
    <>
      <SiteHeader links={false} />
      <main className={`page ${styles.main} enter`}>
        <div className={styles.icon}>
          <LogoMark size={88} />
          <span className={styles.ring} aria-hidden="true" />
        </div>
        <span className={styles.badge}>Version {VERSION}</span>
        <h1>Silicon Mode for Mac</h1>
        <p className={styles.lede}>
          Drag Silicon Mode to Applications and open it. The first face you’ll see is Bounce, a CRT screensaver
          that shows each agent as a moving light. Pick any of the six faces in Settings.
        </p>
        <ul className={styles.reqs}>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> macOS 26 or later</li>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> Lid tilt requires a MacBook with a lid-angle sensor</li>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> Signed with Developer ID and notarized by Apple</li>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> No account required for local use</li>
        </ul>
        <div className={styles.ctas}>
          <ButtonLink href={FILE} variant="primary" download>
            <Download size={15} strokeWidth={2} aria-hidden="true" /> {`Download Silicon Mode ${VERSION} (${SIZE})`}
          </ButtonLink>
          <ButtonLink href="/app?demo" variant="ghost" as={Link}>
            Try the dashboard with sample data <ArrowRight size={15} strokeWidth={2} aria-hidden="true" />
          </ButtonLink>
          <ButtonLink href="/" variant="ghost" as={Link}>
            Back to Silicon Mode
          </ButtonLink>
        </div>
        <p className={styles.lede} style={{ fontSize: 12, marginTop: 24, wordBreak: "break-all" }}>
          SHA-256 <code>{SHA256}</code>
        </p>
      </main>
      <SiteFooter />
    </>
  );
}
