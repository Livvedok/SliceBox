# User guide / Руководство пользователя

The interface currently uses English labels. Russian instructions below retain those labels so controls can be located directly.

## English

### Graphical tools and viewport controls

The top bar follows Add model → Cut & edit → Export. **Change tool** opens graphical cards grouped under Cut, Modify and Arrange. Hover any operation card or the selected tool title to see its animated before/after explanation; the **?** button opens it on click. These examples never modify your model and respect Reduce Motion.

Select an object in the scene or in the viewport's object menu. The floating toolbar names the current target and offers Move, Rotate and Resize. A model selection controls the model; a cutter selection controls that cutter; a plane gets Move/Rotate. The sliders button opens exact values. White model grips resize uniformly around the center. Solid cutters retain proportional and independent-axis grips; their chain button switches Keep shape / Stretch axes.

Selection bounding boxes, hover cages and redundant cutter mesh wires are removed. Resize grips are visible only in Resize. Functional cutting shapes and contours remain visible. Pin dimensions and individual key coordinates are under expandable sections.

### Import, select, and inspect

Use **Add model** for binary or ASCII STL files. Select a model in the list or viewport; Command-click extends model selection. Use the wheel/pinch to zoom, right-drag or Left Shift + left-drag to orbit, and F to frame the selection. Model handles and numeric fields control position/rotation. Camera movement remains available during editing.

### Move the camera pivot

Hold Space and move two fingers on the trackpad, or drag with the middle mouse button. This pans the scene by moving the camera and orbit target together. Orbit and zoom keep the moved pivot; a yellow marker shows it. Press F or select different geometry to return to a selection-based pivot. Space takes priority over painting or cutting; releasing it restores normal gestures.

### Cut with shapes

Choose **Shape cut** under **Separate**. Add a **Sphere**, **Box**, or **Cylinder**; a sphere can be stretched into an ellipsoid and a box into a rectangular prism. Planes can be added to the same plan. Select a cutter card or click its translucent volume in the viewport. Other enabled cutters remain visible with their own colors.

Choose **Move**, **Rotate**, or **Resize**. In Resize, colored face handles control the local X/Y/Z axes; white corner handles scale all dimensions together. **Linked** makes a face drag or numeric size change proportional; **Independent** changes only that axis. While already dragging a resize handle, holding Shift temporarily makes it proportional. Dimensions resize about the cutter center. Numerical sizes are displayed in world millimetres, including the model scale.

Move cutters across the outer surface to create accessible assembly parts. Preview partitions every cutter first; overlapping volumes create separate intersection pieces. Key pins are then fitted to the actual final mating pairs, with material coverage and socket collision checks. Each cutter has its own key settings and maximum count per mating joint. Every retained joint must fit at least one automatic key when pins are enabled. Finish positions/sizes before **Fit / refresh pins**. Manual keys are checked against the same final plan. Preview and Apply remain one operation; one Undo restores the original model.

Shape cutters use the saved assembly-plan data. Painted regions and shell proposals remain available through Assembly builder; disable them to use a shape/plane plan. Cutting does not require automatic part detection.

### Cut one area or use several planes

Open **Plane cut** and place/rotate the plane with its axis controls. **Whole model** affects all intersected geometry. **One area** lets you pick a closed section in the viewport or its Area chip: the selected contour is yellow and unselected contours remain joined.

Choose **Add another plane** to build a sequence. Set each plane's position and scope; switch cards to revise it. Purple contours identify other queued planes. The whole sequence runs as one operation on the primary model; other selected models stay untouched by a scoped plan. Limits are 12 planes and 256 intermediate cells.

A single scoped contour can fail to detach a part if another connection remains elsewhere. A complete multi-plane plan can remove those connections together. Set all required cuts before generating the full preview.

### Add and adjust pins

Enable **Add key pins** on the planes that need a joint. Set profile, width, height, clearance, spacing and count. Finish positioning every plane and selecting its area, then use **Refresh keys** on each plane. Keys are fitted to the final mating surfaces of the complete plan. You can drag a key or use its controls and per-key overrides, including flipping the key/socket side.

Spacing applies within the plane. Across planes, actual socket collisions are checked. Keys cannot span a third piece, leave their two mating parts, or enter a protected contour. If there is no retained mate, a key cannot be created merely by increasing the count. Keep both sides when you need the joint; otherwise disable keys on that interface. For a small joint, reduce width/height or move the cut, then preview again.

### Preview, apply, undo, and export

**Preview** computes a result without replacing the original. **Compare** helps inspect before/after; **Apart** moves pieces apart for viewing. Select a piece to inspect its gap independently or separate all pieces. These positions are visual only: exported STLs retain assembly coordinates. Use F if the separated pieces leave the frame.

**Apply** commits the validated result. One Undo restores the source for a multi-plane operation. Export the current, selected, or preview parts using **Export STLs**. Existing destination files are protected; use a different/empty folder when a filename already exists.

### Repair and assembly proposals

Under **Shape → Repair mesh**, review diagnostics before choosing repairs. Stitching, winding fixes and hole caps address particular defects; **Rebuild solid** changes the representation at the selected resolution. Compare before/after before applying, especially for fine details and gaps.

In **Assembly builder**, set detection sensitivity before detection. Lower values favor larger assemblies; higher values expose more small branches. Review highlighted proposals and fitted-box guides. Adjust seams, use shaped cutters or paint the surface, and inspect the resulting keys and cuts before Apply. Detection is geometric and can miss or over-segment details; it is not semantic recognition.

### Save projects and print

Save `.slicebox` to retain model geometry, transforms, painted regions and assembly-plan data. Legacy `.printbox` projects can be opened too. Unapplied plane stacks are not saved; apply a reviewed plan before closing. Exported STL geometry goes into your printer's normal slicer for supports, layers, resin/exposure settings and the final job file.

## Cut only the areas you choose

Shape cut shows the active cutter's actual intersection surfaces in teal. Draw a cut shows these surfaces once an open path has at least two anchors, updating as you add or drag anchors. The path does not have to be closed. A translucent cutting curtain appears while drawing, including a draft segment from the first anchor to the pointer. Closing a path retains the curtain and highlights its closed cutting wall. Free cuts use exact extrusions; the precision setting no longer controls their boundary.

Choose **Cut areas → Choose areas**. Click numbered surfaces in the viewport or their **Area** buttons to toggle one or several. Yellow surfaces will be cut; gray surfaces remain connected. Selection is per cutter in a shape plan. **All areas** restores a full cut; **Clear area selection** deselects all areas. Preview requires at least one selected area. If moving a cutter changes or merges its areas, select them again before cutting.

Select a different cutter from the plan to adjust its own areas. Pins are fitted after the complete plan has been partitioned and unselected connections have been restored. A cut that still reconnects elsewhere cannot detach a piece; select the other required interfaces or adjust the cut.

**Clear all** in Cut sequence removes every plane, including the first one; **Add a plane** starts a new plan. **Clear all** in Shape cut removes all cutting objects and their pins; Undo restores that shape plan. **Delete cutting path** clears a free-cut path. These actions keep the original model geometry.

## Русский

### Графические инструменты и управление в сцене

Верхняя строка показывает Add model → Cut & edit → Export. **Change tool** открывает карточки категорий Cut, Modify и Arrange. Наведите курсор на карточку операции или её текущее название, чтобы увидеть анимацию «до/после»; **?** открывает объяснение по щелчку. Примеры не меняют модель и учитывают системное уменьшение движения.

Выберите объект в сцене или меню плавающей панели. Панель показывает цель и предлагает Move, Rotate, Resize. Выделение модели управляет моделью, выделение резака — резаком; плоскость можно перемещать и вращать. Значок ползунков открывает точные значения. Белые ручки модели изменяют размер пропорционально вокруг центра. Объёмные резаки сохраняют независимые оси; кнопка цепочки переключает Keep shape / Stretch axes.

Рамки выделения, каркасы при наведении и лишние проволочные сетки резаков удалены. Ручки размера видны только в Resize. Рабочие фигуры и контуры разрезов остаются в сцене. Размеры штифтов и отдельные координаты доступны в раскрывающихся разделах.

### Импорт и осмотр

Нажмите **Add model** для бинарного или текстового STL. Выбирайте модель в списке или сцене; Command + щелчок добавляет модель к выделению. Колесо/жест трекпада меняет масштаб, правая кнопка с перетаскиванием или левый Shift + левая кнопка вращает камеру, F показывает выделенное целиком. Положение и поворот задаются манипуляторами и числовыми полями. Камера доступна и при редактировании.

### Перенос центра вращения камеры

Удерживайте Space и перемещайте два пальца по трекпаду либо перетаскивайте средней кнопкой мыши. Камера и центр вращения перемещаются вместе. Вращение и масштабирование сохраняют новый центр; он отмечен жёлтой меткой. F или новое выделение возвращает центр к выбранной геометрии. Space имеет приоритет над рисованием и разрезанием.

### Разрезы объёмными фигурами

В разделе **Cut** выберите **Shape cut**, добавьте **Sphere**, **Box** или **Cylinder**. Сферу можно вытянуть в эллипсоид, куб — в прямоугольный бокс. Плоскости добавляются в тот же план. Выбирайте резак карточкой или щелчком по полупрозрачному объёму; остальные включённые резаки видны своими цветами.

Включите **Move**, **Rotate** или **Resize**. Цветные ручки граней меняют локальные X/Y/Z, белые углы масштабируют все размеры. **Linked** сохраняет пропорции при перетаскивании грани и числовой правке; **Independent** меняет одну ось. Если во время уже начатого перетаскивания зажать Shift, размер изменяется пропорционально. Изменение происходит относительно центра резака. Числовые размеры показаны в мировых миллиметрах с учётом масштаба модели.

Для доступной сборки выводите резаки через внешнюю поверхность модели. Предпросмотр сначала разбивает модель всеми резаками; пересечения объёмов становятся отдельными деталями. Затем штифты рассчитываются по итоговым сопрягаемым деталям с проверкой материала и пересечения гнёзд. У каждого резака свои настройки и максимум штифтов на одно соединение. При включённых автоматических штифтах хотя бы один должен помещаться на каждом итоговом соединении. Сначала закончите положение и размеры, затем используйте **Fit / refresh pins**. Ручные штифты проверяются по тому же общему плану. Применение — одна операция с одной отменой.

Резаки сохраняются в данных плана сборки. Окрашенные области и готовые оболочки доступны в Assembly builder; отключите их для плана объёмных и плоских разрезов. Автоопределение деталей для Shape cut не требуется.

### Одна область и несколько плоскостей

В **Plane cut** переместите и поверните плоскость осевыми манипуляторами. **Whole model** затрагивает всю пересечённую геометрию. В **One area** выберите замкнутый контур в сцене или кнопкой Area: он станет жёлтым, остальные контуры останутся соединёнными.

Кнопка **Add another plane** добавляет плоскость в последовательность. Настройте положение и область каждой; переключайтесь между карточками для правки. Фиолетовые контуры принадлежат другим плоскостям плана. Последовательность применяется к основной модели одной операцией; посторонние выделенные модели локальный план не меняет. Ограничения: 12 плоскостей и 256 промежуточных ячеек.

Один локальный контур может не отделить деталь, если в другом месте остаётся связь. Несколько плоскостей могут убрать такие связи вместе. Сначала задайте все нужные разрезы, затем рассчитывайте общий предпросмотр.

### Штифты и ответные гнёзда

Включите **Add key pins** на нужных плоскостях. Задайте профиль, ширину, высоту, зазор, расстояние и количество. После настройки всех областей нажмите **Refresh keys** для каждой плоскости. Расчёт использует сопрягаемые поверхности общего результата. Штифт можно перетащить или настроить отдельно, в том числе поменять стороны штифта и гнезда.

Минимальное расстояние относится к одной плоскости; между плоскостями проверяются реальные пересечения гнёзд. Штифт не должен заходить в третью деталь, выходить за материал двух сопрягаемых деталей или попадать в защищённый контур. Без сохранённой ответной детали соединение невозможно: сохраните обе стороны или отключите штифты на этой границе. Для маленького соединения уменьшите размер или переместите разрез и повторите предпросмотр.

### Предпросмотр, применение и экспорт

**Preview** рассчитывает результат, сохраняя исходник. **Compare** показывает сравнение; **Apart** разносит детали для осмотра. Можно выбрать одну деталь и менять её разнос независимо либо разнести все. Положение меняется только на экране: экспорт сохраняет координаты сборки. Если детали вышли из кадра, нажмите F.

**Apply** применяет проверенный результат. Одна отмена возвращает исходную модель после всей последовательности плоскостей. В **Export STLs** можно сохранить текущие, выделенные или предварительно рассчитанные детали. Существующие файлы не перезаписываются: при совпадении имени выберите другой/пустой каталог.

### Исправление сетки и предложения сборки

В **Shape → Repair mesh** сначала изучите диагностику. Сшивка, исправление ориентации и закрытие отверстий устраняют отдельные дефекты; **Rebuild solid** перестраивает тело с выбранным разрешением. Перед применением сравните результат, особенно мелкие детали и зазоры.

В **Assembly builder** задайте чувствительность перед определением деталей. Низкие значения предлагают крупные части, высокие — более мелкие ответвления. Проверьте подсвеченные детали и направляющие боксами. Поправьте границы, примените объёмные резаки или рисование по поверхности, проверьте соединения и разрезы до Apply. Геометрическое определение может пропускать детали или делить лишнее; это не семантическое распознавание.

### Проекты и дальнейшая печать

`.slicebox` сохраняет геометрию, трансформации, окрашенные области и данные плана сборки. Старые `.printbox` также открываются. Неприменённый набор плоскостей не сохраняется: примените проверенный план перед закрытием. Затем откройте STL в обычном слайсере принтера, чтобы добавить поддержки, настроить слои/экспозиции и получить файл задания.

## Large models

STL imports and saved projects have no fixed file-byte or two-million-face cutoff. Available RAM and the native library's array address range still determine what can be processed. Invalid coordinates, malformed files and invalid editing results are still rejected.

For models above 100,000 faces, Find parts searches a temporary simplified mesh and maps proposals to the original. The imported model is preserved at full resolution. Treat these as editable suggestions; Preview checks the cuts and fits pins on the original geometry. Detection can be cancelled while the camera/event loop remains available.
