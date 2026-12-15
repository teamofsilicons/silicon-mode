import type { Metadata } from "next";
import Link from "next/link";
import { ArrowRight, Check, Download } from "lucide-react";
import { ButtonLink } from "@teamofsilicons/silicon-ui/button-link";
import { SiteHeader } from "@/components/SiteHeader";
import { SiteFooter } from "@/components/SiteFooter";
import { LogoMark } from "@/components/Logo";
import styles from "./download.module.css";

// Filled in by the release (scripts/release-mac.sh → web/public/downloads/).
const VERSION = "0.1.6";
const FILE = `/downloads/SiliconMode-${VERSION}.dmg`;
const SHA256 = "bc60a15119cbbc629ea42d33200ea9bd0824aea60bf16abc4bb44d38c507e8e1";
const SIZE = "13.7 MB";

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
          Signed with Developer ID and notarized by Apple. Drag Silicon Mode to Applications, open it and choose
          a face. While agents work, tilt your MacBook below 75° or leave your Mac idle for three minutes.
        </p>
        <ul className={styles.reqs}>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> macOS 26 or later</li>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> Lid tilt requires a MacBook with a lid-angle sensor</li>
          <li><Check size={15} strokeWidth={2.4} aria-hidden="true" /> All six faces work without an account</li>
        </ul>
        <div className={styles.ctas}>
          <ButtonLink href={FILE} variant="primary" download>
            <Download size={15} strokeWidth={2} aria-hidden="true" /> Download Silicon Mode {VERSION} ({SIZE})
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
