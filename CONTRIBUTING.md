# Contributing / Участие в разработке

Contributions from humans and AI coding agents are welcome. Start with the [project scope](docs/PROJECT.md), [architecture](docs/ARCHITECTURE.md), and [development guide](docs/DEVELOPMENT.md). Agents must also read [AGENTS.md](AGENTS.md).

## Make a change

1. Reproduce the issue and identify the relevant geometry, state, or viewport path.
2. Work on a focused branch and keep unrelated files unchanged.
3. Preserve original geometry on failure, cancellation, and stale requests. Use the existing validation and atomic history/export paths.
4. Add a meaningful synthetic regression when fixing a geometry or state bug. For UI changes, inspect the native result and exercise the affected interaction.
5. Run the relevant existing checks. Use `bash scripts/test.sh` for the full geometry, interaction, and independent STL audit before a distributable change.
6. Update both README languages when the user workflow changes. Update architecture/agent instructions when implementation entry points or invariants change.
7. Open a pull request explaining the concrete problem, resulting behavior, validation, and remaining limits. State whether AI assistance was used when helpful to review; authors remain responsible for correctness and licensing.

Do not submit private models, secrets, runtime weights, downloaded vendor software, `.build`, `dist`, or generated result dumps. Prefer generated fixtures you can redistribute. Include input size/settings and hardware for performance claims. Physical assembly/print claims need actual trials; a manifold audit alone is insufficient.

The app source is AGPL-3.0-or-later. Preserve notices and review licenses before adding dependencies. The native runtime has separate third-party notices. Do not add external AI setup, printer profiles, or retired support features as an incidental dependency of a model-editing improvement.

## Reporting a bug

Include the app version, macOS version, architecture, tool/settings, and reproducible steps. For geometry problems, include the error text, approximate triangle count and a small shareable fixture if possible. Describe what changed in Preview versus Apply and whether Undo restores the original. Share personal or licensed source models only when you have permission.

## По-русски

Перед правками прочитайте описание проекта, архитектуру и руководство разработчика; ИИ-агентам также нужен `AGENTS.md`. Воспроизведите ошибку, внесите точечное изменение, сохраните проверки топологии и исходники при сбоях. Для ошибки геометрии/состояния добавьте осмысленный синтетический пример, для UI проверьте реальное взаимодействие. Выполните подходящие проверки, обновите EN/RU инструкции и опишите в PR поведение, результаты и ограничения. Не отправляйте личные модели, секреты, веса и результаты сборки. Указывайте версию, систему, шаги, настройки и размер модели в отчётах об ошибках.
