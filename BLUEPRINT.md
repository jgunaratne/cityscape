# Zoneborough — simulation boundaries

- The host owns a `City` in shared play. The same `src/shared/sim.ts` also runs locally in solo play, so shared code must stay free of DOM and Three.js state. City terrain is keyed per save, never a mutable current-map global. The 3D view is a bounded sample of activity, not the commuter model.
- The web app and the iOS app read each other's city saves and backup files. Change the save format in both, or not at all.
- Milestones are derived from peak population, so they need no field in the save. A city is paid when a monthly tick carries its peak past a milestone.
