import Link from "next/link";
import { ArrowDownToLine, ArrowUpRight, Coffee, Fingerprint, LaptopMinimal } from "lucide-react";
import { SiteHeader } from "@/components/SiteHeader";
import { SiteFooter } from "@/components/SiteFooter";
import { BounceHero } from "@/components/landing/BounceHero";
import { LaptopHero } from "@/components/landing/LaptopHero";
import { FacesGallery } from "@/components/landing/FacesGallery";
import { AgentsSection } from "@/components/landing/AgentsSection";
import { Anywhere } from "@/components/landing/Anywhere";
import { InView } from "@/components/landing/InView";
import { FILE, VERSION } from "@/lib/mac-release";
import styles from "./landing.module.css";

export default function Home() {
  return (
    <>
      <SiteHeader />
      <main className={styles.home}>
        <BounceHero />

        <section id="faces" className={"page " + styles.section}>
          <h2>Six faces, rendered live on your Mac.<br />
            <span>Preview the same three sessions in each scene.</span>
          </h2>
          <FacesGallery />
        </section>

        <section id="how" className={styles.wash}>
          <div className={"page " + styles.section + " " + styles.split}>
            <div className={styles.text}>
              <h2>How it works</h2>
              <dl className={styles.steps}>
                <div>
                  <dt><LaptopMinimal />Tilt the lid or step away</dt>
                  <dd>With an agent running or a Silicon connected, tilt a supported MacBook below 75° or leave your Mac idle for three minutes.</dd>
                </div>
                <div>
                  <dt><Coffee />Your Mac stays awake</dt>
                  <dd>After a five-second countdown, your screensaver appears. Follow each session, read the latest activity, and answer questions as they arrive.</dd>
                </div>
                <div>
                  <dt><Fingerprint />Come back when you’re ready</dt>
                  <dd>For the first minute you can exit freely. After that, use Touch ID or your six-digit PIN. An optional alarm sounds if someone closes the lid while agents are active.</dd>
                </div>
              </dl>
            </div>
            <div className={styles.laptop}><LaptopHero /></div>
          </div>
        </section>

        <section id="agents" className={"page " + styles.section + " " + styles.split}>
          <div className={styles.text}>
            <h2>One place for all your agents.</h2>
            <p>Silicon Mode finds sessions on your Mac and shows what each one is doing, even when two agents use the same tool.</p>
            <p>Each Silicon appears once, for as long as it’s connected. Questions from its individual sessions come through under its name.</p>
          </div>
          <AgentsSection />
        </section>

        <section id="anywhere" className={styles.wash}>
          <div className={"page " + styles.section + " " + styles.split}>
            <div className={styles.text}>
              <h2>Answer from anywhere.</h2>
              <p>When an agent needs a decision, reply from the screen or open the dashboard on your phone. Your answer syncs across devices.</p>
              <p>See recent activity for each Mac and a daily map of when your agents worked.</p>
              <div className={styles.actions}>
                <Link className={styles.primary} href="/app">Open dashboard <ArrowUpRight size={15} /></Link>
                <Link className={styles.secondary} href="/app?demo">Try with sample data</Link>
              </div>
            </div>
            <InView once><Anywhere /></InView>
          </div>
        </section>

        <section className={styles.end}>
          <div className={"page " + styles.bottom}>
            <div>
              <h2>Put your Mac in Silicon Mode.</h2>
              <p>Free for macOS 26 or later. All six faces work without an account.</p>
            </div>
            <div>
              <a className={styles.download} href={FILE} download><ArrowDownToLine size={16} /> Download for Mac</a>
              <Link className={styles.version} href="/download">Version {VERSION} &amp; installation <ArrowUpRight size={13} /></Link>
            </div>
          </div>
        </section>
      </main>
      <SiteFooter />
    </>
  );
}
