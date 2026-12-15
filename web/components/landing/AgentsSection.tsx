import { ProviderMark } from "@/components/ProviderMark";
import { SUPPORTED } from "@/lib/providers";
import styles from "./AgentsSection.module.css";

export function AgentsSection() {
  return (
    <ul className={styles.agents} aria-label="Supported agents">
      {SUPPORTED.map(p => (
        <li key={p.id}>
          <ProviderMark id={p.id} size={32} />
          {p.id === "silicon" ? "Silicons" : p.name}
        </li>
      ))}
    </ul>
  );
}
