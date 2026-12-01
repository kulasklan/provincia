# CLAUDE.md — Provincia

Read GAME_DESIGN.md first. It is the source of truth for scope, story and roadmap.

## Project
- Engine: Godot 4.x, language: GDScript. 2D isometric city-builder, Windows target.
- Original IP only. Never copy names, art, text, music or code from Caesar IV or other games.

## Rules
- Work phase by phase from the roadmap. Finish and verify a phase before starting the next.
- Keep content data-driven (JSON/Resource files); no hard-coded building or scenario stats in logic code.
- Every building/tile has a `sprite` field; v1 uses simple generated colored shapes so art can be swapped later.
- Keep scripts small and organized: scenes/, scripts/, data/, assets/.
- After each change, tell the owner exactly what to do to test it (open project, press F5, what to click).
- Commit to git after each working step with a clear message, then push to GitHub (`git push`, remote `origin`, private repo).
- The owner is not a programmer: explain results in plain language, keep answers short.
- Ask before big design changes; otherwise make reasonable choices and note them.

## First task
Phase 1: Godot project skeleton, isometric grid, camera pan/zoom, road and building placement with
placeholder shapes, housing + food + water, simple budget HUD, one sandbox map.
