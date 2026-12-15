"use client";
import { FacePreview, PREVIEWS } from "./FacePreview";
import styles from "./FacesGallery.module.css";

export function FacesGallery() {
  return (
    <ul className={styles.grid}>
      {PREVIEWS.map((face) => (
        <li key={face.id} className={styles.tile}>
          <div className={styles.screen}>
            <FacePreview face={face.id} className={styles.canvas} />
          </div>
          <div className={styles.meta}>
            <h3>{face.name}</h3>
            <p>{face.summary}</p>
          </div>
        </li>
      ))}
    </ul>
  );
}
