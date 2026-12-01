# Guided teaching verification record — 2026-11-02

> 历史资料。本页记录旧课表或旧方案，现行课程制作按[课程包制作规范](<D:/CodexData/CodexActive/2026-11-12/snow-speaks-experience/outputs/均衡版排课/课程包制作规范.md>)执行。

Local implementation only. No commit, COS publication, production deployment or database migration was performed in this revision. Previous formal-live verification reports describe the previous production build, not this revision.

## Validation and release boundary

- Flutter analyze: no issues.
- Focused Flutter suite: 21 tests passed, including six-course small/desktop layout, summary word/IPA clicks, preview/capture isolation, microphone gating, navigation and assistance persistence.
- Backend curriculum/evidence suite: 15 tests passed, including passive two-context evidence and prevention of assisted mastery.
- Fruit script checked for no orange/choice steps and model-before-practice ordering. Summary component rendered with real fonts to `work/guided-review/summary.png` and visually inspected. This is component rendering, not a live-browser or human microphone acceptance.
- `git diff --check` passed.

## Production update

Published on 2026-11-02 after explicit user authorization. App/backend and immutable fruit resources are active. Corrected the web base href to /scene/ and added a pre-deploy guard. Live login, bundle hash, fruit manifest, automatic playback and synthetic-microphone guided practice passed; see guided-live-verification.json. Local test server is stopped. Human study remains pending.

## B1.01 six-lesson revision — local preview, 2026-11-02

This later revision is local only and supersedes the local-server status above. Scope is exactly the six B1.01 lessons, using food-04 / food-05 as teaching references. Those two source lessons and other existing course scripts are unchanged by this revision.

- Each target now has spoken Chinese meaning, an English model, and immediate capture on the same model/follow-read beat. Phrases and complete sentences are introduced after their words; supported expression precedes the short situation. No choice screens or added practice targets. Li and China remain consistent through the unit.
- Chinese meanings preserve the English display instead of replacing it with the narration text. Meaning audio advances directly into the model without the former fixed pause. Final narration plays before the shared summary.
- 48 new recordings passed the existing audio/alignment checks and a separate transcription pass. Metadata is in `data/curriculum/teaching-audio.json`; reviewed WAVs are in `work/b101-guided-v2`. The local proxy serves only manifest-listed, hash-verified WAVs. Nothing was uploaded to COS or deployed. A future production release must publish these reviewed assets and integrate their immutable release into production media delivery first.
- Validation: 15 backend evidence/curriculum tests; 2 authoring/audio integrity tests; 8 focused Flutter tests including all six courses at small/desktop sizes and immediate capture; Flutter analyze clean; debug web build with `/scene/` base; Chinese glyph coverage checked. Human microphone/teaching acceptance is still for user testing.
- Local browser smoke passed on the rebuilt bundle: login, course picker, actual narration/model playback, synthetic-microphone automatic oral submission, and My/pause navigation. Report and screenshots: `work/guided-local-live/`. Local server remains running for user testing at `http://127.0.0.1:5296/scene/`.

### Avatar parity repair

The initial B1.01 adapter played verified audio and mouth cues but omitted the teaching phase used by the existing body/face animation path. Its audio completion also returned the avatar to idle while the learner was speaking. The adapter now passes each teaching phase with playback and sends silent listening, support, success and finish transitions. SceneRuntime applies the same `lessonPoseTime`, `applyCourseFace` and secondary motion as the original courses without requiring a TeachingDirector. Audio completion preserves the teaching state; stop/pause still clears it. No new animation reel or randomly timed expression was added.

Validation: Flutter analyze clean; 14 focused course/capture/audio/intent/parity tests and a runtime phase/pause regression passed. Build and browser verification use the local preview only.
