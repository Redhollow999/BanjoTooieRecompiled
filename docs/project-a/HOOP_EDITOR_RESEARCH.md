# In-game hoop placement editor: developer research

**Project A · December 2026 · Experimental local tooling**

During development of Project A's TTC running, swimming and flying challenges, we built a developer-only in-game placement editor. The initial local integration is usable for manual hoop placement. This note shares the design with developers creating custom Tooie minigames.

**Availability:** This is a technical note, not a downloadable editor, public release feature, or drop-in patch. The local implementation is still being refined. The public repository and local working tree should not be assumed to match.

## Motivation

Rather than repeatedly editing world coordinates in C headers, rebuilding and launching, an author can inspect a course in its actual scene, select a hoop, capture Banjo's position, adjust the hoop independently, and save a reviewable draft. Flight placement is particularly awkward without a pause because Banjo continues moving and descending.

## Reusable architecture

Banjo-Tooie Recompiled executes ahead-of-time recompiled game logic alongside a native frontend. This is an engine integration problem, not an emulator memory-editing workflow.

- Keep the editor model separate from the game-specific adapter. Give each gate a stable ID independent of traversal order.
- Use a canonical gate transform: center (x, y, z), plane normal (nx, ny, nz), and positive circular aperture radius. Rendering and scoring should derive geometry from the same transform. Validate orientation against the native race kernel; explicitly document angle conventions and units.
- Capture player position and facing together at a safe simulation boundary. Treat the player anchor and gate center separately, with an explicit vertical offset.
- Provide live selection/highlighting, translation, yaw/pitch, face-next-gate and undo/redo. Ordinary movement with an unfrozen overlay makes inspection easier.
- Scope editing to the intended logical scene and course, not just the native map ID: imported logical rooms may share a host map.
- Preserve accepted course data. Store separate versioned JSON drafts with a baseline, review diff and completion marker. Reject incomplete or invalid drafts without replacing the last valid preview. Protect already accepted gate sections, including ordering and adjacency where necessary.

An illustrative synthetic data model (not the exact local JSON schema):

```json
{
  "version": 1,
  "course": "example-run",
  "logicalRoom": "example-room",
  "gates": [
    {"id": "g01", "order": 1, "center": [0, 100, 0],
     "normal": [0, 0, 1], "radius": 100}
  ]
}
```

Validate finite coordinates, unique IDs, traversal order, scene identity, orientation, and supported aperture before publication. Preserve native float values for untouched gates.

## Suggested engine adapter

Illustrative pseudocode, not names of public APIs or verified hook locations:

```text
EditorAdapter:
    currentLogicalRoom()
    challengeActive()
    capturePlayerAtSafePoint()
    setSimulationPaused(bool)
    updateDebugCamera(input)
    publishValidatedPreview(course)
    restoreNormalControlsAndCamera()
```

Gate simulation at a verified engine boundary while editor input, UI and rendering continue. Do not implement freeze by repeatedly overwriting player coordinates while gravity and collision continue. Challenge countdowns, resource depletion and progression must not advance during authoring. Scene transitions, restart and editor exit must release the pause and restore normal controls. Edit outside active challenges, and exclude authoring features from ordinary player builds.

## Authoring workflow

1. Enter the intended scene in an isolated developer build, outside a race or dialogue.
2. Open the overlay, choose run/swim/flight and select a gate by stable ID.
3. Move Banjo to a suitable anchor, freeze if needed, capture position/facing and place the gate with a vertical offset.
4. Nudge XYZ, adjust yaw/pitch and inspect from several camera angles. Save a new draft version, reload and verify.
5. Review the diff separately before promoting a draft to the playable scoring course. Previewing a gate is not the same as validating race progression.

The initial local controls include F6 (overlay), F7 (freeze/resume), F8 (capture), F9 (place), F10 (face next), Page Up/Down (select), Ctrl+S/L (save/reload) and Ctrl+Z/Y (undo/redo). A command interface also supports precise numeric adjustments. Compact-keyboard alternatives and unfrozen player movement have been reported completed in the local iteration; consult the current developer-build guide for final bindings.

## Validation and limitations

The isolated editor/reference tests reported 512 passing assertions (104 portable editor and 408 native mapping assertions). All 127 reference gates survived native header export with byte-identical compiled values for untouched gates, and the reference checkpoint kernel accepted a center crossing for each. These were offline tests, not full gameplay race replays.

The subsequent local integration guide records working flight freeze, independent camera and draft preview; manual authoring is underway. Remaining work includes exposing insert/delete/reorder and aperture editing in runtime controls, independently instrumenting resource/countdown freeze behavior, replaying all three revised races after reviewed promotion, and refining input ergonomics.

Other minigame types will need their own scoring, actor and lifecycle adapters. The reusable part is the authoring workflow and separation of data, preview and gameplay.

## Sharing and contributions

Developed through AI-assisted implementation and review with human-directed design and in-game testing. Feedback from recomp/mod developers on safe update boundaries, reusable editor interfaces, validation and course formats is welcome.

No ROMs, extracted game assets, private saves, local snapshots or unreleased binaries are included in this note. Any future public code release should be separately reviewed for integration, licensing and the repository's existing code-only distribution policy.
