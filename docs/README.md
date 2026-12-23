# docs/ — architecture diagrams

| File | Status |
|------|--------|
| `mazdoorlink_architecture.drawio` | **Current.** Matches the shipped app: inspection visits (`visit_requests`), Safepay, hybrid Groq/local voice, Firestore, Cloudinary, chat, earnings, admin. |
| `architecture.drawio` | Historical (FYP report). Predates the inspection-visit pivot — still centred on repair `jobs` and skill catalogs, with no Groq/visit model. |
| `domain_model.drawio` | Historical (FYP report). Same caveat as above. |

When diagrams disagree, `mazdoorlink_architecture.drawio` wins; the other two are
kept only as report artefacts. The systems actually deployed are described by
`firestore.rules`, `firestore.indexes.json`, `firebase/functions/index.js`, and
the "Rollout" section of the root `README.md`.
