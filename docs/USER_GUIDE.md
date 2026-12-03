# User guide / Руководство пользователя

The interface currently uses English labels. Russian instructions below retain those labels so controls can be located directly.

## English

### Import, select, and inspect

Use **Import STL** for binary or ASCII STL files. Select a model in the list or viewport; Command-click extends model selection. Use the wheel/pinch to zoom, right-drag or Left Shift + left-drag to orbit, and F to frame the selection. Model handles and numeric fields control position/rotation. Camera movement remains available during editing.

### Cut one area or use several planes

Open **Plane cut** and place/rotate the plane with its axis controls. **Whole model** affects all intersected geometry. **One area** lets you pick a closed section in the viewport or its Area chip: the selected contour is yellow and unselected contours remain joined.

Choose **Add another plane** to build a sequence. Set each plane's position and scope; switch cards to revise it. Purple contours identify other queued planes. The whole sequence runs as one operation on the primary model; other selected models stay untouched by a scoped plan. Limits are 12 planes and 256 intermediate cells.

A single scoped contour can fail to detach a part if another connection remains elsewhere. A complete multi-plane plan can remove those connections together. Set all required cuts before generating the full preview.

### Add and adjust pins

Enable **Add key pins** on the planes that need a joint. Set profile, width, height, clearance, spacing and count. Finish positioning every plane and selecting its area, then use **Refresh keys** on each plane. Keys are fitted to the final mating surfaces of the complete plan. You can drag a key or use its controls and per-key overrides, including flipping the key/socket side.

Spacing applies within the plane. Across planes, actual socket collisions are checked. Keys cannot span a third piece, leave their two mating parts, or enter a protected contour. If there is no retained mate, a key cannot be created merely by increasing the count. Keep both sides when you need the joint; otherwise disable keys on that interface. For a small joint, reduce width/height or move the cut, then preview again.

### Preview, apply, undo, and export

**Preview** computes a result without replacing the original. **Compare** helps inspect before/after; **Separate** moves pieces apart for viewing. Select a piece to inspect its gap independently or separate all pieces. These positions are visual only: exported STLs retain assembly coordinates. Use F if the separated pieces leave the frame.

**Apply** commits the validated result. One Undo restores the source for a multi-plane operation. Export the current, selected, or preview parts using **Export STLs**. Existing destination files are protected; use a different/empty folder when a filename already exists.

### Repair and assembly proposals

Under **Shape → Repair mesh**, review diagnostics before choosing repairs. Stitching, winding fixes and hole caps address particular defects; **Rebuild solid** changes the representation at the selected resolution. Compare before/after before applying, especially for fine details and gaps.

In **Assembly builder**, set detection sensitivity before detection. Lower values favor larger assemblies; higher values expose more small branches. Review highlighted proposals and fitted-box guides. Adjust seams, use shaped cutters or paint the surface, and inspect the resulting keys and cuts before Apply. Detection is geometric and can miss or over-segment details; it is not semantic recognition.

### Save projects and print

Save `.slicebox` to retain model geometry, transforms, painted regions and assembly-plan data. Legacy `.printbox` projects can be opened too. Unapplied plane stacks are not saved; apply a reviewed plan before closing. Exported STL geometry goes into your printer's normal slicer for supports, layers, resin/exposure settings and the final job file.

## Русский

### Импорт и осмотр

Нажмите **Import STL** для бинарного или текстового STL. Выбирайте модель в списке или сцене; Command + щелчок добавляет модель к выделению. Колесо/жест трекпада меняет масштаб, правая кнопка с перетаскиванием или левый Shift + левая кнопка вращает камеру, F показывает выделенное целиком. Положение и поворот задаются манипуляторами и числовыми полями. Камера доступна и при редактировании.

### Одна область и несколько плоскостей

В **Plane cut** переместите и поверните плоскость осевыми манипуляторами. **Whole model** затрагивает всю пересечённую геометрию. В **One area** выберите замкнутый контур в сцене или кнопкой Area: он станет жёлтым, остальные контуры останутся соединёнными.

Кнопка **Add another plane** добавляет плоскость в последовательность. Настройте положение и область каждой; переключайтесь между карточками для правки. Фиолетовые контуры принадлежат другим плоскостям плана. Последовательность применяется к основной модели одной операцией; посторонние выделенные модели локальный план не меняет. Ограничения: 12 плоскостей и 256 промежуточных ячеек.

Один локальный контур может не отделить деталь, если в другом месте остаётся связь. Несколько плоскостей могут убрать такие связи вместе. Сначала задайте все нужные разрезы, затем рассчитывайте общий предпросмотр.

### Штифты и ответные гнёзда

Включите **Add key pins** на нужных плоскостях. Задайте профиль, ширину, высоту, зазор, расстояние и количество. После настройки всех областей нажмите **Refresh keys** для каждой плоскости. Расчёт использует сопрягаемые поверхности общего результата. Штифт можно перетащить или настроить отдельно, в том числе поменять стороны штифта и гнезда.

Минимальное расстояние относится к одной плоскости; между плоскостями проверяются реальные пересечения гнёзд. Штифт не должен заходить в третью деталь, выходить за материал двух сопрягаемых деталей или попадать в защищённый контур. Без сохранённой ответной детали соединение невозможно: сохраните обе стороны или отключите штифты на этой границе. Для маленького соединения уменьшите размер или переместите разрез и повторите предпросмотр.

### Предпросмотр, применение и экспорт

**Preview** рассчитывает результат, сохраняя исходник. **Compare** показывает сравнение; **Separate** разносит детали для осмотра. Можно выбрать одну деталь и менять её разнос независимо либо разнести все. Положение меняется только на экране: экспорт сохраняет координаты сборки. Если детали вышли из кадра, нажмите F.

**Apply** применяет проверенный результат. Одна отмена возвращает исходную модель после всей последовательности плоскостей. В **Export STLs** можно сохранить текущие, выделенные или предварительно рассчитанные детали. Существующие файлы не перезаписываются: при совпадении имени выберите другой/пустой каталог.

### Исправление сетки и предложения сборки

В **Shape → Repair mesh** сначала изучите диагностику. Сшивка, исправление ориентации и закрытие отверстий устраняют отдельные дефекты; **Rebuild solid** перестраивает тело с выбранным разрешением. Перед применением сравните результат, особенно мелкие детали и зазоры.

В **Assembly builder** задайте чувствительность перед определением деталей. Низкие значения предлагают крупные части, высокие — более мелкие ответвления. Проверьте подсвеченные детали и направляющие боксами. Поправьте границы, примените объёмные резаки или рисование по поверхности, проверьте соединения и разрезы до Apply. Геометрическое определение может пропускать детали или делить лишнее; это не семантическое распознавание.

### Проекты и дальнейшая печать

`.slicebox` сохраняет геометрию, трансформации, окрашенные области и данные плана сборки. Старые `.printbox` также открываются. Неприменённый набор плоскостей не сохраняется: примените проверенный план перед закрытием. Затем откройте STL в обычном слайсере принтера, чтобы добавить поддержки, настроить слои/экспозиции и получить файл задания.
