# Project description / Описание проекта

## English

**SliceBox is an AI-generated app for easy model slicing for 3D prints.** It is a native macOS editor for dividing an STL model into manageable, keyed parts that can be printed separately and assembled afterward.

The intended workflow is import → plan cuts → adjust joints → preview → apply → export STLs. The product prioritizes approachable camera controls, visible cut boundaries, editable proposals, and keeping the original model safe until a validated edit is applied.

### Current product

- Local processing on macOS 14+, with a universal Apple Silicon / Intel app.
- SwiftUI interface, SceneKit viewport, Swift geometry/state code, and a C++ bridge to Manifold/Clipper2.
- Scoped and whole-model cuts, multiple planes, pins/sockets, repair, surface painting, shaped cutters, and other model-editing operations.
- Geometric part proposals with adjustable sensitivity, based on fitted boxes and narrow connections.
- STL import/export and JSON project persistence using `.slicebox`; legacy `.printbox` files remain readable.

“AI-generated” describes how the software is developed. The current app has no embedded LLM, hosted inference, support-placement model, or external AI setup. Automatic part proposals use geometry algorithms and need human review; they do not identify semantic anatomy or guarantee expert assembly boundaries.

### Product boundaries

SliceBox prepares geometry. Use your printer's slicer afterward to generate layers, exposure settings, supports, and printer-specific output. Printer profiles, PM7 generation, network transfer, and the earlier LLM/support experiments are outside the current product.

Mesh audits check finite geometry, closure, edge orientation, manifold edges/vertex fans, duplicate/degenerate triangles, and STL precision. These are necessary geometry checks, not proof of physical printability, every possible self-intersection, or mechanical assembly clearance. Material/printer calibration and physical test prints remain part of the user's workflow.

### Development principles

1. Keep operations reviewable: Preview and Compare before Apply; one meaningful undo step for a complete operation.
2. Preserve originals on errors, cancellation, and stale background results.
3. Keep dense-mesh work off the UI thread, with cancellation and bounded intermediate complexity.
4. Fit keys to actual final mating surfaces; protect unselected contours and unrelated models.
5. Improve automatic proposals without presenting guesses as semantic understanding or measured superiority to experts.
6. Keep the distributable small and self-contained; do not add a required service or model download silently.

## Русский

**SliceBox — приложение для простой разрезки моделей для 3D-печати, созданное с помощью ИИ.** Это нативный редактор macOS, который делит STL-модель на удобные детали со штифтами для раздельной печати и последующей сборки.

Основной процесс: импорт → план разрезов → настройка соединений → предпросмотр → применение → экспорт STL. Приоритеты — понятное управление камерой, видимые контуры разрезов, корректируемые предложения и сохранность исходной модели до применения проверенного результата.

### Текущее приложение

- Локальная работа на macOS 14+; универсальная сборка Apple Silicon / Intel.
- Интерфейс SwiftUI, сцена SceneKit, геометрия и состояние на Swift, C++-мост к Manifold/Clipper2.
- Локальные и общие разрезы, несколько плоскостей, штифты/гнёзда, исправление сетки, рисование по поверхности, объёмные резаки и другие операции.
- Геометрическое предложение деталей с регулируемой чувствительностью по облегающим боксам и узким соединениям.
- Импорт/экспорт STL и JSON-проекты `.slicebox`; чтение старых `.printbox`.

«Создано с помощью ИИ» относится к разработке программы. В текущем приложении нет встроенной LLM, облачного инференса, модели расстановки поддержек или отдельной настройки ИИ. Автоопределение использует геометрические алгоритмы и требует проверки человеком; оно не распознаёт анатомию и не гарантирует экспертные границы сборки.

### Границы продукта

SliceBox подготавливает геометрию. Послойное задание, экспозиции, поддержки и формат принтера создаются затем в слайсере принтера. Профили принтеров, генерация PM7, сетевая отправка и прежние эксперименты с LLM/поддержками не входят в текущую версию.

Аудит проверяет корректность координат, замкнутость, ориентацию рёбер, манифолдность рёбер и вершин, дублирующиеся/вырожденные треугольники и точность STL. Это необходимые проверки геометрии, но не доказательство физической печатаемости, отсутствия всех самопересечений или точной посадки соединения. Калибровка и пробная печать остаются частью рабочего процесса.

### Принципы разработки

1. Предпросмотр и сравнение до применения; одна отмена для целой операции.
2. Сохранность исходника при ошибках, отмене и устаревших фоновых результатах.
3. Обработка плотных сеток вне UI-потока, с отменой и ограничениями сложности.
4. Штифты по фактическим сопрягаемым поверхностям, защита невыбранных контуров и посторонних моделей.
5. Улучшение автоопределения без неподтверждённых обещаний семантического распознавания и превосходства над экспертом.
6. Компактная самостоятельная сборка без неявно добавленных сервисов и загрузок моделей.
