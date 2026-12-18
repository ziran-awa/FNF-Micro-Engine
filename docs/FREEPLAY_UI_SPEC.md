# Freeplay 界面尺寸规格

给美术用的尺寸清单。所有数字都是**逻辑分辨率 1280×720 下的像素**，游戏按屏幕比例整体缩放，
所以直接按这个坐标系出图即可（想更清晰可以出 2 倍图，运行时缩小）。

- 逻辑画布：**1280 × 720**
- 左上角为原点，x 向右、y 向下
- 面板高度是动态的：`FlxG.height - 88`，即 720 屏下 **632**，安卓更宽的屏会更高

---

## 0. 贴图清单（用 PNG 替换运行时画的圆角矩形）

下表的「显示尺寸」就是贴图**在游戏里的显示大小**。贴图本身建议按 **2 倍**画
（例如 620×64 的图导出 1240×128），代码里用 `setGraphicSize` 缩回显示尺寸，
在 1080p 手机上正好 1:1 清晰。

描边、圆角都画在图里，不要在尺寸外额外留边。

| # | 贴图 | 显示尺寸 | 圆角 | 说明 |
|---|---|---|---|---|
| 1 | 详情面板底 `panel` | 536 × 632 | 16 | 高度随屏幕变，见下方「可拉伸」 |
| 2 | 标题栏底 `panelHeader` | 488 × 96 | 12 | |
| 3 | 难度胶囊 `chipDifficulty` | 高 20，宽 ≥ 48 | 6 | 宽度跟着难度名变 |
| 4 | 数值条轨道 `barTrack` | 488 × 6 | 3 | 4 条共用 |
| 5 | 数值条填充 `barFill` | 488 × 6 | 直角 | 4 种颜色，也可画 1 张白图由代码着色 |
| 6 | 分隔线 `divider` | 488 × 1 | — | 上下两条共用，1×1 拉伸也行 |
| 7 | 筛选胶囊（选中）`chipFilterOn` | 78 × 26 | 8 | |
| 8 | 筛选胶囊（未选）`chipFilterOff` | 78 × 26 | 8 | |
| 9 | 搜索框 `searchBar` | 620 × 42 | 10 | |
| 10 | 放大镜 `searchIcon` | 16 × 16 | 正圆 | 手柄另算：3 × 9 转 −45° |
| 11 | 行卡片（未选）`rowNormal` | 620 × 64 | 10 | |
| 12 | 行卡片（选中）`rowSelected` | 620 × 64 | 10 | 选中时整行还会左移 12px，图里不用留 |
| 13 | 面板封面占位 `thumbPanel` | 72 × 72 | 10 | 没有相册封面时显示 |
| 14 | 行封面占位 `thumbRow` | 48 × 48 | 8 | 同上 |
| 15 | 图标 `icon*` | 20 / 26 / 34 | — | 正方形，现有 `warn/*.png` 是 100×100 缩放来的 |

### 可以拉伸的（做成九宫格最稳）

| 贴图 | 拉伸轴 | 不拉伸的边 |
|---|---|---|
| 详情面板底 | 纵向（屏幕高度变） | 上下各 24、左右各 24（包住圆角） |
| 难度胶囊 | 横向（难度名长度变） | 左右各 10（圆角 6 + 余量） |
| 数值条轨道 | 横向 | 左右各 4 |
| 分隔线 | 横向 | — |

**数值条填充不要画圆角**：它是用 `scale.x` 做比例缩放的，带圆角的图会被横向压变形。

### 想带投影就这样算画布

现在面板投影是 3 层模拟：外扩 13、整体下移 8。要让 PNG 直接带上阴影：

- 贴图尺寸：**562 × 658**
- 面板本体在贴图里的偏移：**(13, 5)**
- 其余元素坐标全部以本体左上角为准

不带阴影就按 536 × 632 画，代码里我保留现有的投影层。

---

## 1. 整体布局

| 区块 | 位置 (x, y) | 尺寸 |
|---|---|---|
| 你知道吗条 | (26, 24) | 536 × 30（圆角 8） |
| 详情面板 | (26, 62) | 536 × 632（高 = 屏高 − 88） |
| 搜索框 | (`rowLeftX()`, 62) | 690 × 42 |
| 曲目数文字 | (`rowLeftX()`, 110) | 字号 14 |
| 行卡片列表 | x = `rowLeftX()`，首行 y = 136 | 每行 770 × 64（右端 80 在屏幕外，可见 690），行距 72（行高 64 + 间距 8） |
| 难度 ← 箭头 | (376, 142) | 帧 49 × 90 |
| 难度 → 箭头 | (446, 142) | 帧 49 × 90 |

右侧列表 x 是 `FlxG.width - 770 + 80`（`SongMenuItem.rowLeftX()`，1280 屏 = 590）——
行是「从右边伸出画面」的，右端 80px 落在屏幕外（`ROW_RIGHT_BLEED`），
所以右对齐的星级/徽章一律按 `ROW_VISIBLE_WIDTH = 690` 摆。

---

## 2. 详情面板 `FreeplayDetailPanel`

### 外框

| 项 | 值 |
|---|---|
| 尺寸 | 536 × 632 |
| 圆角 | 16 |
| 填充 | `0xE3141B33`（深藏青，约 89% 不透明） |
| 描边 | 1px `0x33FFFFFF` |
| 投影 | 3 层，外扩 5 / 9 / 13，透明度 15% / 7.5% / 5%，整体下移 8 |

### 内部元素（坐标相对面板左上角，内边距 `PAD = 24`）

| 元素 | 位置 | 尺寸 | 圆角 | 配色 / 说明 |
|---|---|---|---|---|
| 标题栏底 | (24, 24) | 488 × 96 | 12 | `0x591E2C55` |
| 封面缩略图 | (36, 36) | 72 × 72 | 10 | 占位底 `0xFF243052`，描边 1px `0x40FFFFFF` |
| 歌名 | (112, 38) | 最大宽 360 | — | 24px，`0xFFFFFFFF` |
| 曲师 | (112, 70) | 最大宽 360 | — | 15px，`0xFFB4C6E6` |
| 难度胶囊 | (112, 94) | 高 20，宽 = max(48, 文字宽 + 16) | 6 | 底 `0x593F7BFF`；文字 12px `0xFFA9C6FF`，内边距 8 / 2 |
| NEW 徽标 | (464, 38) | 34 × 34 | — | `warn/news.png` |
| 成绩行图标 | (26, 142) | 20 × 20 | — | `warn/news`（通关过）/ `warn/error`（没通关） |
| 成绩行文字 | (54, 144) | 最大宽 458 | — | 13px，`0xFF8FA3C8` |
| 统计行 ×3 | y = 176 | 每列宽 162.67 | — | 图标 20 × 20，x = 24 / 186.67 / 349.33，y = 178；文字 x = 图标 + 28，17px 白 |
| 数值条 ×4 | y = 214 / 264 / 314 / 364 | 轨道 488 × 6 | 3 | 轨道 `0x3DFFFFFF` |
| ↳ 填充 | y = 上方 y + 21 | 488 × 6（`scale.x` 表示比例） | 3 | 蓝 `0xFF4FA3FF` / 绿 `0xFF59D98C` / 橙 `0xFFFFA94A` / 紫 `0xFFB388FF` |
| ↳ 标签 | (24, 上方 y) | — | — | 14px，`0xFF8FA3C8` |
| ↳ 数值 | 右对齐到 x = 512，y 同标签 | — | — | 14px 白 |
| ↳ 说明 | (24, 上方 y + 30) | — | — | 11px，`0xFF6C7FA5` |
| 分隔线 | (24, 418) | 488 × 1 | — | `0x2EFFFFFF` |
| 「本地回放」 | (24, 432) | — | — | 18px 白 |
| 筛选胶囊 ×4 | y = 464，x = 24 + i × 86 | 78 × 26 | 8 | 选中 `0xFFFFFFFF` / 未选 `0x26FFFFFF`；文字 13px 居中 |
| 空状态图标 | (68, 512) | 26 × 26 | — | `warn/unknown.png`，alpha 0.8 |
| 空状态文字 | (106, 514) | — | — | 15px，`0xFF8FA3C8` |
| 底部分隔线 | (24, 面板高 − 40) | 488 × 1 | — | `0x2EFFFFFF` |
| 底部提示 | (24, 面板高 − 30) | — | — | 12px，`0xFF6C7FA5` |

四条数值条的含义：音符数（0–1000）、长按音符（0–200）、滚动速度（0–4）、键数（0–9）。

---

## 3. 搜索框

| 项 | 值 |
|---|---|
| 位置 / 尺寸 | (626, 62) / 620 × 42，圆角 10 |
| 填充 | `0x99101628` |
| 描边 | 1px `0x33FFFFFF` |
| 放大镜圆环 | 16 × 16 @ (15, 12)，描边 2px `0xFFAEC2E2`，圆角 8（正圆） |
| 放大镜手柄 | 3 × 9 @ (28, 25)，绕 (1, 0) 旋转 −45° |
| 「搜索歌曲」 | (44, 11)，17px `0xFFC7D6EE` |
| 右侧提示 | 13px，`0xFF6C7FA5`，右对齐 |

上表坐标相对搜索框左上角。

---

## 4. 行卡片 `SongMenuItem`

| 项 | 值 |
|---|---|
| 位置 | x = `rowLeftX()`，第 i 行 y = 136 + i × 72 |
| 尺寸 | 770 × 64（可见 690），圆角 10 |
| 未选中 | 填充 `0xC21F2947`，描边 1px `0x24FFFFFF` |
| 选中 | 填充 `0xF2E3B23C`（金黄），描边 1px `0x66FFFFFF`，整行**左移 20px**（`ROW_SELECT_SHIFT`） |
| 横向弧度 | 离选中行越远越右移，`arcOffset()` 上限 `ROW_ARC_MAX = 20` |
| 悬停 | 未选中行底色提亮 `+0.12`（`ROW_HOVER_BG_BOOST`），光晕 `+0.18` |
| 封面缩略图 | 52 × 52 @ (`ROW_THUMB_X`, 8)，圆角 8；无封面时用占位 `0x59233458` |
| 歌名 | (100, 9)，21px，`0xFFE9F0FF` |
| 曲师 | (100, 34)，14px，`0xFF9FB2D0` |
| 难度星级 | 5 颗 14px 星，起点 `x = 690 − 20 − 96 − 62 − 14 = 498` |
| 评级徽章 | 右对齐到 `690 − 20 − 96 − 8`，原始帧 52 × 54（GOOD / GREAT 会额外上移 8） |

行卡片内部坐标相对行左上角。`ROW_RIGHT_BLEED` 那段 80px 在屏幕外；
`ROW_ARC_MAX`（20）同时从右对齐基准里减掉，否则弧度最大的那几行会把星星/徽章推出屏幕右缘。

---

## 5. 图标

`assets/preload/images/warn/` 里的四张原图都是 **100 × 100**，运行时等比缩放：

| 图标 | 用途 | 运行时尺寸 |
|---|---|---|
| `notice.png` | 统计行「音符数」 | 20 × 20 |
| `unknown.png` | 「时长」、回放空状态、随机曲目 | 20 × 20 / 26 × 26 |
| `news.png` | BPM、NEW 徽标、通关成绩行 | 20 × 20 / 34 × 34 |
| `error.png` | 无谱面 / 未通关成绩行 | 20 × 20 |

---

## 6. 配色速查

| 名称 | 值 |
|---|---|
| 面板底 | `0xE3141B33` |
| 面板描边 | `0x33FFFFFF` |
| 标题栏 | `0x591E2C55` |
| 正文白 | `0xFFFFFFFF` |
| 次级文字 | `0xFFB4C6E6` |
| 弱化文字 | `0xFF8FA3C8` |
| 极弱文字 | `0xFF6C7FA5` |
| 轨道 | `0x3DFFFFFF` |
| 行底（未选） | `0xC21F2947` |
| 行底（选中） | `0xF2E3B23C` |
| 搜索框底 | `0x99101628` |

---

## 7. 改尺寸时动哪个常量

| 想改的东西 | 常量位置 |
|---|---|
| 面板位置 / 宽度 | `FreeplayState.NOVA_PANEL_X` / `NOVA_PANEL_Y` / `NOVA_PANEL_WIDTH` |
| 面板内边距 | `FreeplayDetailPanel.PAD`（改这个，内部所有元素跟着走） |
| 封面缩略图 | `FreeplayDetailPanel.THUMB_SIZE` |
| 行卡片宽高 / 间距 | `SongMenuItem.ROW_WIDTH` / `ROW_HEIGHT` / `ROW_GAP` |
| 行右端伸出屏幕外的宽度 | `SongMenuItem.ROW_RIGHT_BLEED`（右对齐元素据此算） |
| 选中让位 / 横向弧度上限 | `ROW_SELECT_SHIFT` / `ROW_ARC_MAX` |
| 列表首行位置 | `SongMenuItem.ROW_TOP` |
| 行内缩略图 / 文字 | `ROW_THUMB_SIZE` / `ROW_THUMB_X` / `ROW_THUMB_Y` / `ROW_TEXT_X` / `ROW_NAME_Y` / `ROW_ARTIST_Y` |
| 你知道吗条高度 / 内边距 | `DailyQuote.BAR_H` / `PAD_X` |
| 搜索框高度 | `FreeplayState.NOVA_SEARCH_HEIGHT` |

`ROW_TOP` 和各行的 `intendedX` / `intendedY` 是列表位置唯一入口，改布局只动这两处。

---

## 8. 贴图来源（2026-10-31 起）

| 部位 | 用的图 | 备注 |
|---|---|---|
| 行卡片底（胶囊） | `assets/menuExtendHide/freeplay/song/mask.png` | 560×60 白色剪影，运行时拉伸到 620×64 并 `color` 染色；未选中染 `#1F2947`，选中染角色主色 |
| 详情面板 / 搜索框 / 数值条 | `RoundRectArt` 运行时生成 | 纯色圆角，颜色见第 6 节 |
| 统计行图标 | `assets/preload/images/free-ui/{notes,time,BPM}.png` | 200×200 白图，画到 22×22 |
| 状态图标 | `assets/preload/images/warn/{notice,unknown,news,error}.png` | 20 / 26 / 34 |
| 角色图标 | `images/icons/icon-<id>.png`（Psych：`<mod>/images/icon-<id>.png`） | 取第一帧，铺到 72×72 居中 |

`assets/menuExtendHide/` 在 `project.hxp` 里注册进 default 库的 `images/` 下，
所以代码里写 `Paths.image('menuExtendHide/freeplay/song/mask')` 就能取到；
往这个文件夹里加图不用改代码。

### 主色从哪来

按顺序取：

1. Psych 角色 JSON 的 `healthbar_colors: [r, g, b]`（作者亲手定的颜色，最准）；
2. 角色图标像素的主色（丢掉过暗/过亮像素 + 16 级量化投票 + 提亮 22%）；
3. 兜底：玩家位绿色 `#66FF33`、对手位红色 `#FF4444`。

同一个颜色用在：背景染色 + 频谱条、选中行的底色、详情面板标题栏/难度胶囊/图标描边。

---

## 9. 2026-11-01 的改动（布局微调 + 新控件）

- **专辑浮层整体关掉**：Nova 布局下右侧是行卡片列表，浮动的专辑封面会盖住好几行，
  `FreeplayState.syncAlbumVisibility()` 把 `albumRoll` 与 `albumVisualizer` 都藏起来
  （脚本调用照旧，只是看不见）。想恢复老布局就把 `NOVA_LAYOUT` 关掉。
- **详情面板的角色图标**：图标本体 60×60（`THUMB_INNER`），居中放在 72×72 的方块里
  （方块左上角 `PAD+12`），留 6px 边给方块圆角。
- **滚动速度行多了 −/+ 按钮**：两个 20×20 圆角方块，右边距 `PAD`，分别在
  `panelWidth-PAD-54+2` 与 `panelWidth-PAD-22`，纵向对齐该行文字（数值条第 3 行）。
  这一行的数值文字右边缘要让出 58px（`SPEED_BUTTONS_WIDTH + 4`），显示成 `1.0  ×1.00`。
- **频谱条加粗**：`FreeplayBackdrop.BAR_COUNT` 40 → 30、槽内占比 0.52 → 0.58，
  条宽从 16px 变成约 25px；静音时也留 3px 底线，不再整排消失。

> 坐标坑：`FlxSpriteGroup` 的子对象加进去时会被 `preAdd()` 平移一次（加了组的 x/y），
> 所以子对象的坐标其实是**世界坐标**；运行期再定位（图标、难度胶囊、数值条、按钮）
> 必须自己补上组的偏移，否则会飘到面板左上角外面。面板里统一走 `wx()` / `wy()`。

---

## 10. 2026-11-01 第二次调整（滚动速度改成「单曲设置」）

之前那一版的 −/+ 改的是**全局**倍率，所有歌一起变；现在改成按歌独立，入口也换成了弹窗。

### 详情面板上

- 速度行右侧不再是 −/+，而是一个 **62×20** 的「设置 ▸」胶囊（圆角 6，底 `0x2EFFFFFF`），
  右上角对齐数值条行（`x = panelWidth - PAD - 62`，`y = 214 + 2*50 - 2`）。
- 这一行的数值文字右边要让出 `62 + 8 = 70px`，显示成 `1.0  ×1.20`。
- 这首歌的倍率不是 1.0 时胶囊文字变橙（`0xFFFFA94A`）、底变暖白，一眼能看出被改过。
- 底部提示：`← → 切换难度    O 歌曲设置    确认键 开始`。

### 「歌曲设置」弹窗（`SongSettingsSubState`）

520×280 圆角 18 的深色面板，居中；背景一层 `0xB3000000` 遮罩。

| 元素 | 位置（面板内） | 尺寸 |
| --- | --- | --- |
| 标题「歌曲设置」 | (24, 22) | 20px |
| 曲名副标题 | (24, 52) | 13px，宽 472，单行裁切 |
| 分隔线 | (24, 84) | 472×1 |
| 「滚动速度」标签 | (24, 118) | 16px |
| 说明小字 | (24, 144) | 12px |
| − / + 按钮 | 右侧，各 32×32 圆角 8 | 间距留 70px 放数值 |
| 数值 `×1.00` | 两按钮之间居中 | 20px，橙色 |
| 「恢复默认速度」 | (24, 186) | 132×34 |
| 底部提示 | (24, 246) | 12px |

交互：`←/→` 点一下走 0.05，按住 0.42s 后每 0.07s 连发；`恢复默认`把值设回 1.0；
`ESC`/点面板外关闭。关闭时才写盘（`Preferences.flushSongScrollSpeeds()`）。

### 存档

`Save.options.songScrollSpeeds: Map<String, Float>`，key 由
`Preferences.songScrollSpeedKey(songId, variation)` 生成（`songId` 或 `songId:variation`）。
值为 1.0 时直接从表里删掉，存档不会越滚越大。

生效点仍是 `Strumline.resetScrollSpeed()`：`scrollSpeed = 谱面速度 × 本曲倍率`。

---

## 11. 2026-11-01 第三次调整（弹窗置顶 / 选中演出 / 行内小图标 / 难度星级）

### 弹窗为什么「不置顶」

Freeplay 是 `MainMenuState` 的子状态，自己又开了两台相机（`funnyCam`、`rankCamera`），
按 `FlxG.cameras.list` 的顺序**排在主相机后面**；而所有 Freeplay 物体都被
`forEach(bs -> bs.cameras = [funnyCam])` 挂到了后加的那台相机上。
子状态默认画在主相机上，于是整块弹窗被 Freeplay 的界面压住。

- `SongSettingsSubState` 现在自己开一台相机：`FlxCamera(0,0,FlxG.width,FlxG.height)`，
  `bgColor = TRANSPARENT`，`FlxG.cameras.add(cam, false)` 加在最后，`cameras = [popupCam]`。
- `close()` / `destroy()` 里 `FlxG.cameras.remove()`。
- 另外子状态打开时 flixel 默认停掉父状态的绘制（`persistentDraw`），弹窗背后会纯黑；
  `FreeplayState.openSongSettings()` 先把它设成 `true`，并监听 `subStateClosed` 还原原值。

### 行卡片选中效果

| 效果 | 参数 |
| --- | --- |
| 往左让位 | `ROW_SELECT_SHIFT = -10`（`selectShift` 平滑插值） |
| 背后主色光晕 | 行本体四周各外扩 12px，ADD 混合，常态 α=0.22、节拍脉冲 α=0.45 |
| 左侧主色竖条 | 4×34，圆角 2，位于 `x=4` |
| 选中瞬间闪光 | `set_selected()` 里把光晕 alpha 顶到峰值，之后 `update()` 回落 |

### 行卡片小图标 + 难度星级

- 缩略图方块（48×48，`x=10 y=8`）里叠一张角色小图，取 `CharacterIconArt.getFrame(songCharacter)`，
  按短边装进 34×34（`ROW_ICON_SIZE`）。相册封面还在它下面当底。
- 行尾 5 颗 12px 星（`ROW_STAR_SIZE`，间距 2），起点 `x = 620-96-68-14 = 442`；
  评级徽章占最右 96px。歌名/曲师的裁切宽度收到 `ROW_TEXT_MAX = 348`（72 → 420），不会压到星星。
- 详情面板标题栏右下角也有一排 15px 星（`425, 96`，间距 3，总宽 87），跟难度胶囊同一行。
- 星星是运行时画的（`StarArt.getStar(size, color)`，2×2 超采样），没有用
  `freeplay/freeplayStars` 图集 —— 那是「星数递增」的序列图，单帧尺寸/偏移各不相同，缩放会错位。
- 星级数据 = `SongDifficulty.difficultyRating`（元数据 `ratings`）；Psych 模组基本不写，
  按难度名兜底：nightmare 5 / erect·hard 4 / normal 3 / easy 2。

---

## 12. 2026-11-01 第四次调整（图标按 mod 归属 / 行卡片图标位置）

### 图标为什么不能走 Polymod 合并池

Polymod 把所有启用的 mod 合并进同一个虚拟库，`Assets.exists(Paths.image('icon-bf'))`
只问「有没有」，不问「谁的」—— 于是模组 A 的歌可能显示模组 B 画的 `icon-bf`。
Psych 的规则是「当前 mod → 全局 mod → 游戏包」，永远不跨模组拿同名图。

`CharacterIconArt.getFrame(charId, modFolder)` 现在的顺序：

| 角色 id 形式 | 取图顺序 |
| --- | --- |
| `psych:<mod>/<name>`（带归属） | ① 角色 JSON 的 `healthIcon.id` + `healthIcon.modFolder` → ② 该 mod 的 `icon-<name>` → ③ 游戏包 |
| 裸名字（`bf` / 周 JSON 的 icon 名） | ① 这首歌所属 mod 的 `icon-<name>` → ② **游戏包的同名图标** → ③ 角色数据（唯一归属 / V-Slice） |

两条路最后都还有「猜文件名」与「V-Slice 像素图集」兜底。所有磁盘读取都绕开合并池
（`PsychModHandler.loadModIconFrame` / `loadBaseIconFrame`），`icon-<name>` 同时支持
`images/icons/` 和老的 `images/` 根目录两种放法。

配色走同一套归属：`readPsychHealthColor(charId, modFolder)` 先读「这首歌的 mod」里的角色 JSON，
再退到「唯一提供这个名字的 mod」；缓存 key 也带上 mod，否则同名角色会互相污染。

调用方传上下文：`FreeplaySongData.modFolder` → `FreeplayChartInfo.charModFolder` →
详情面板 / `applyBackdropAccent`；行卡片直接 `refreshRowIcon(source.songCharacter, source.modFolder)`。

### 行卡片小图标位置

跟详情面板同一个坑：`SongMenuItem` 是 `FlxSpriteGroup`，子对象坐标是**世界坐标**
（`preAdd()` 加过组偏移，组的 x 约 626）。运行期再写 `ROW_THUMB_X` 这种局部值，
图标会跑到屏幕左上角那一带。现在统一写 `x + ROW_THUMB_X + ...` / `y + ...`。

顺带修了评级徽章：`buildRowRank()` 原来写死 `sp.x = ROW_WIDTH - 96`（绝对坐标），
实际会落到行的左边外面，改成 `x + ROW_WIDTH - 96`。

---

## 13. 2026-11-29 第五次调整（source-nf 对齐 / 过场 / 你知道吗 / 滚动）

### 行卡片：从 source-nf 补回的三处行为

| 行为 | 实现 | 对照 source-nf |
| --- | --- | --- |
| 选中左移 | `ROW_SELECT_SHIFT = -20`，`selectShift` 平滑插值 | `SongRect.chooseX = onFocus ? -20 : 0` |
| 离选中行越远越右移 | `rowArcX = arcOffset(offset, rowStep)`，每帧由 layout 直接写 | `SongRect.calcX()` 的 `moveX` 公式 |
| 入场后继续跟随 | 入场收尾置 `doLerp = true` | —— 这条是 bug 修正 |

`arcOffset()` 的距离基准从 source-nf 的「离屏幕中心」换成「离选中行的行数」：本布局选中行固定
在顶部，且 `funnyCam.scroll.y` 会滚到几千 px，用屏幕中心当基准会把整列的弧度算错。
曲线形状不变（`pow(t × 10, 1.8)`，source-nf 里最远一行约 63px），但**夹在 `ROW_ARC_MAX = 20`**：
行尾的星级与评级徽章是贴屏幕右缘的，超过这个量就开始出画。因此 `buildRowStars()` /
`buildRowRank()` 的右对齐基准各减掉了 `ROW_ARC_MAX`，弧度最大的那几行右端也不会被裁。

### 三层「过场」

| 时机 | 函数 | 效果 |
| --- | --- | --- |
| 选中变化 | `SongMenuItem.playSelectFlash()` | 底色 0.22s 灌入 + 左侧竖条 0.26s 长出（先 `updateSelected()` 再闪光，否则拿到的是上一首的主色） |
| 切歌 | `FreeplayDetailPanel.playSwitch(dir)` | 标题 / 曲师顺着列表方向**竖直**滑入 14px 并淡入（往下切从下方顶上来，0.18s / 0.2s） |
| 确认进歌 | `FreeplayState.playLaunchOutro()` | 其余行按「离选中行多远」错峰 0.3s 抽出，详情面板左移淡出，你知道吗 0.22s 隐掉 |

`playSwitch` 的方向来自 `refreshDetailPanel(curSelected - prevSelected)`：滚动提交走的是
`changeSelection(0)`，入参 `change` 恒为 0，拿不到方向。`dir == 0`（进界面首帧、切难度）直接跳过。

`playSwitch` 动的是 `offset` 不是 `x` —— `FreeplayDetailPanel` 是 `FlxSpriteGroup`，子对象坐标是
世界坐标，写 `x` 会把文字甩到左上角。

退场（`goBack()`）前会对每一行 `cancelEnter()`：入场分支每帧写 x，会把退场补间顶回去。

### 你知道吗 `DailyQuote`（`DailyQuoteApi` + `DailyQuoteBar`）

| 项 | 值 |
| --- | --- |
| 位置 / 尺寸 | (26, 24)，536 × 30，圆角 8 |
| 填充 / 描边 | `0x2E071018` / 1px `0x1FFFFFFF` |
| 徽标 | 「你知道吗」14px `0xFF8FB4FF`，正文从 `PAD_X + max(56, 徽标实测宽) + 10` 起 |
| 正文 | 14px；有内容 `0xFFD7E3F7`、加载中 / 空数据 `0xFF8FA3C8`、失败 `0xFFFFB454` |
| 数据源 | **本地文案池**（`DailyQuoteApi.LOCAL_QUOTES`，按天轮换，见第 14 节）；在线一言只在 `USE_REMOTE = true` 时启用 |

四态：加载中（`正在获取今日一言` + 循环点，0.4s 一步）/ 有内容（`正文 —— 出处`）/ 失败
（`获取失败（原因），点这里重试`）/ 空数据（`今天没有内容，点这里重试`）。后两态点一下就重发。

四个必须自己兜的坑（代码注释里也写了）：

1. `URLLoader` 被 GC 就永远收不到回调 ⇒ 静态字段 `inFlight` 钉住；
2. 没有内置超时 ⇒ `FlxTimer` 8 秒；**超时也必须先 `cleanup()`**，否则 `inFlight` 一直挂着那条
   死掉的连接，之后每次 `fetch()` 只排队不发请求 —— 重试按钮从此失灵；
3. `load()` 当场抛出时同样要先 `cleanup()`（不会有任何事件回来）；
4. 4xx / 5xx 在 cpp 上可能只是「COMPLETE 一页 HTML」，所以额外监听 `HTTPStatusEvent`，
   失败原因写成 `服务返回 HTTP 404`；一次请求可能连发好几个事件，用 `settled` 闸门保证只报一次。

一天只请求一次（按 `2026-11-29` 这种 dayKey 内存缓存），同一天多界面共享，并发只排队不重发；
**不写盘**（装饰性内容不值得为它在存档目录里多一个可能损坏的文件）。

「拿到了 JSON 但没有内容」判为**空数据**，「拿回来的根本不是 JSON」才判**解析失败** —— 两者文案不同。

### 滚动

| 项 | 改动 |
| --- | --- |
| 滚轮 | `bound(FlxG.mouse.wheel, -3, 3)`（原来是 `-1,1`，桌面一档 ±3 被压成 1 行） |
| 相机跟随 | 距离自适应：位移越大 `boost` 越高（上限 3×），长列表大跳不再「慢慢蹭过去」 |
| 裁剪 | 相机一动就重裁；`visible` 与 `active` 两档余量分开（关 `active` 等于停 `update()`，得提前唤回） |
| 绘制 | `SongItemGroup.draw()` 用静态数组复用；空列表早退时**先把 `FlxCamera._defaultCameras` 还回去** |

---

## 14. 2026-11-29 第二轮（随机行图标 / 抽签动画 / 角色选择过场 / 本地一言）

### 随机曲目那一行

| 项 | 值 |
| --- | --- |
| 图标 | `microui/freeplay/random`（400×400 彩色骰子），装进 52px 方块里的 44px 图标层，**不染色** |
| 歌名 / 曲师 | `随机曲目` / `从当前列表里随机挑一首` |
| 星级 | 0 星（`refreshRowStars(0)`） |

装载走 `applyRowIconAsset(key)` → `FlxG.bitmap.add(Paths.image(key))`：`Paths.image()` 返回的是
**字符串资源 key**，而图标层要的是 `FlxGraphic`。它和角色小图共用 `applyRowIconGraphic()` 的
缩放/居中/基准登记 —— 两边的长宽比都不一样（V-Slice 的 300×150、Psych 的方图、骰子的 400×400），
居中算法必须共用，否则总有一边贴不到方块中心。

⚠ 行卡片是**池化复用**的：这一格上一轮可能是首有封面的歌，所以随机分支除了藏 `rowThumb`，
还必须把 `rowHasThumb` 清成 `false` —— 紧随其后的 `applyRowVisibility()` 是按 `rowHasThumb`
重算可见性的，只写 `.visible = false` 会被它当场覆盖回 `true`，随机行上就挂着上一首的封面。

### 随机抽签动画 `playRandomRoulette()`

抽签 = 列表快速滚过一长串行、逐渐减速、停在抽中的那一行。直接跳到结果的话，玩家只会觉得
「点了没反应，然后突然进歌」。

| 项 | 值 |
| --- | --- |
| 步数 | `ROULETTE_STEPS = 16`（≈1 秒） |
| 位置推进 | `1 - (1-t)^2.2`（ease-out），落点是 `start + dir * travel` 对活行数取模 |
| 每格间隔 | `ROULETTE_STEP_FAST 0.035s` → `ROULETTE_STEP_SLOW 0.17s`（按 `t²` 增长） |
| 最少滚过 | `ROULETTE_MIN_TRAVEL = 9` 格（目标就在隔壁也要「转起来」，不够就加一整圈） |

三个实现要点：

1. **只在活着的行上走**：`grpCapsules.members` 里可能残留 `killMembers()` 之后没被复用的死成员
   （换筛选 / 搜索时），直接按下标取模会跳到看不见的行上。先收集 `alive` 的 members 下标数组。
   进动画前还要校验目标本身（`indexOf >= 0 && alive`），否则早退路径会立刻回调、把
   `curSelected` 写成一个死行/`-1`。
2. **中途不调 `changeSelection()`**：那个函数要重算分数、刷详情面板、切预览音频，每格跑一遍
   等于把整张歌单重绘十几遍。抽签只改 `curSelected` / `curSelectedTarget` 和「上一格」「这一格」
   两行的 `selected`，落定后由 `capsuleOnConfirmRandom()` 调一次 `changeSelection()` 提交。
3. ⚠ **`update()` 里要补一次 `updateSelectionScroll()`**：抽签期间状态是 `Exiting`，
   `handleInputs()` 第一行就 return，而列表位置的缓动正好写在它里面 —— 不补的话抽签时
   列表完全不移动（只有选中底色在跳），看起来像卡死。现在 `update()` 里有
   `if (rouletteActive) updateSelectionScroll(elapsed);`。

落定后的收尾拆到 `resolveRandomPick()`：原来的「取歌 → 收敛难度/变体 → 按 instrumental 选择
进 `capsuleOnConfirmDefault()`」一字未改，只是从抽签动画的回调里调。

### Freeplay ⇄ 角色选择

| 方向 | 之前 | 现在 |
| --- | --- | --- |
| 进 CharSelect | 淡出 0.8s，0.9s 才切（中间 0.1s 纯黑） | 淡出 0.55s，0.62s 切；卡片飞出 `0.38 + dist*0.05` |
| 回 Freeplay | 淡入 0.8s | 淡入 0.6s（与淡出对称） |
| CharSelect 自己 | 淡入 0.8s / 渐变条 1s / 退场 0.8s | 0.6s / 0.85s / 0.6s |

`switchState()` 之后新界面还要跑一遍 `create()`（加载整屏 `charSelect/*` 的图）。旧版是
「0.8 秒淡到全黑、再干等 0.1 秒才切」，那 0.1 秒纯黑 + 加载卡顿叠在一起，看起来就是
「黑一下、又黑一下，画面才出来」。现在淡出与切场几乎无缝，黑场刚好盖住加载。

⚠ CharSelect 退场那三处时长**必须一致**：`switchState()` 挂在 `camFollow` 那条补间的
`onComplete` 上，谁先结束都不会触发切场。

### 你知道吗：默认本地文案

| 项 | 值 |
| --- | --- |
| 开关 | `DailyQuoteApi.USE_REMOTE = false`（默认本地） |
| 文案池 | `LOCAL_QUOTES`，46 条中文短句，部分带角色署名（Boyfriend / Girlfriend / Pico …） |
| 轮换 | `pickLocal()`：按「自 1970 年起的第几天」取模 —— 同一天恒定、跨天必换、重启不打乱顺序 |
| 署名显示 | `who` → `正文  ——  署名`（`from` 留空，`showQuote()` 会自动退到 `who`） |

Freeplay 断网也能玩，让顶栏挂一条「获取失败（网络不可用）」很掉价，所以默认本地。
在线一言那一整套（8s 超时、HTTP 状态码、`settled` 结算闸门、`inFlight` 强引用）**没有删**，
改 `USE_REMOTE = true` 就能切回去。

本地模式下界面只会出现「有内容」态；加载中 / 失败 / 空数据三态作为兜底保留（远端模式与
「文案池被清空」时才会用到）。

---

## 15. SongMenuItem 位置系统重构（对齐 source-nf `SongRect`）

### 病灶：三层缓动串联

滚动时每一行的横坐标被**连续插值了三次**：

1. `FreeplayState.curSelectedFloat`（`SELECT_SCROLL_RATE = 22`）—— 列表焦点；
2. `SongMenuItem.baseX`（`smoothLerpPrecision(..., 0.256)`）—— 行自己又插了一遍；
3. `funnyCam.scroll.y`（`CAMERA_FOLLOW_RATE = 7.5`）—— 相机跟随时再滞一次。

三者叠加就是「按下去要等一会儿才开始动、松手还要滑一段」。而且第 2 层是**每帧对几十行各算一次**
`MathUtil.smoothLerpPrecision`，滑得越快开销越高。

source-nf 的 `SongRect` 只有一层缓动（`songsMove.lerpSmooth = 8`，由相机承载），行本身零 y 插值。

### 新结构

| 量 | 类型 | 说明 |
| --- | --- | --- |
| `targetPos:FlxPoint` | 外部每帧写 | 槽位（`layoutCapsulesForScroll()` 给） |
| `selectShift` | **唯一缓动量** | 选中让位，`0.10s`；对应 `SongRect.chooseX` |
| `rowArcX` | 直接量 | 离选中行越远越往右的弧度 |
| `realX` / `realY` | `public` 实时量 | 每帧由 `updateLayout()` 重算 |
| `layoutSuspended` | 挂起闸门 | `true` 时 `draw()` 不写 `x/y`，外部补间独占 |

```haxe
function updateLayout(elapsed:Float):Void {
    realX = targetPos.x + selectShift + rowArcX + enterOffset;
    realY = relayoutY(targetPos.y, elapsed);
}

override function draw():Void {
    if (!layoutSuspended) { this.x = realX; this.y = realY; }
    super.draw();
}
```

- **落地延后到 `draw()`**（`SongRect` 的做法）：`update()` 与绘制顺序解耦，同帧内谁先更新都不影响画面。
- **纵向不插值**：滚动由相机 `scroll.y` 承载，行只跟槽位。`relayoutY()` 仅在 `targetPos.y`
  整体跳变（换筛选 / 搜索 / 难度 / 分页）时做一次 `0.08s` 收敛，收敛到 0.5px 吸附；
  超过一屏的跳变直接落位。滚动阶段它恒等于直通 —— **零滞后**。
- **点击区读 `realX/realY`**：`x` 要到 `draw()` 才落地，`update()` 里读 `x` 会慢一帧。

### 外部演出改用挂起

以前靠 `doLerp = false` + 「反解 baseX」来抢位置控制权（`baseX = x - selectShift - rowArcX`），
任何一处漏减就会横着跳 20px。现在统一成：

```haxe
caps.layoutSuspended = true;   // 演出开始
FlxTween.tween(caps, {...}, ...);
// 演出结束（或交给列表重排）：caps.layoutSuspended = false;
```

`doLerp` / `doJumpIn` / `doJumpOut` / `baseX` / `wasLerping` / `xFrames` / `xPosLerpLol` /
`xPosOutLerpLol` / `frameInTicker` / `frameOutTicker` / `JUMP_STEP` 全部删除（`ROW_MODE` 恒为
`true`，那套胶囊逐帧跳入/跳出在本布局里是死代码）。

涉及的调用点：结算演出、`transitionToCharSelect()`、从 CharSelect 回来、`goBack()`、
`playLaunchOutro()`、`changeDiff()`、收藏抖动。

## 16. 2026-11-29 第六轮（底部斜切功能条 / 行卡片错位修复）

### 16.1 行卡片错位（「胶囊都看不到了」的真因）

第 15 节把位置模型改成「只有 `draw()` 写 `this.x/this.y`」之后，漏了 `FlxSpriteGroup` 的一条性质：
**子对象的坐标是世界坐标**（`preAdd()` 已经把组偏移加进每一层）。组坐标在 `draw()` 里变、子对象
不会跟着走，于是：

- `rowBg` 之类「局部坐标从 0 开始」的层还看得见（只是整体不跟选中让位）；
- `rowThumb`（缩略图）/ `rowIcon`（角色小图）是在 `refreshRow()` 里用**当帧过期的** `x + 局部偏移`
  定位的 ⇒ 停在上一行的位置，看起来和歌名完全错位、整行像「糊成一团」；
- 结果就是**看起来一条完整可辨的行都没有**。

修法：`draw()` 里组坐标落地之后，立刻调 `syncRowLayerPositions()` 把每一层钉回
`组坐标 + 局部坐标`（只写变化超过 0.01px 的层）。局部坐标常量集中在那一处：

| 层 | 局部 x | 局部 y |
| --- | --- | --- |
| `rowGlow` | `-ROW_GLOW_SPREAD` | `-ROW_GLOW_SPREAD` |
| `rowBg` / `rowBgSelected` | 0 | 0 |
| `rowAccentBar` | `ROW_SLANT + 6` | `(ROW_HEIGHT-34)/2` |
| `rowThumbFallback` / `rowThumb` | `ROW_THUMB_X` | `ROW_THUMB_Y` |
| `rowIcon` | `ROW_THUMB_X + (52-w)/2` | `ROW_THUMB_Y + (52-h)/2` |
| `rowName` / `rowArtist` | `ROW_TEXT_X` | `ROW_NAME_Y` / `ROW_ARTIST_Y` |
| 星级（10 层） | `rowStarStartX + i*ROW_STAR_STEP` | `ROW_STAR_Y` |
| 评级徽章 | `ROW_VISIBLE_WIDTH - ROW_ARC_MAX - 96 - ROW_RIGHT_INSET` | 8 |

**约定**：行卡片新增任何层，都必须在这里登记；`refreshRow()` 一类「内容刷新」**不要再写绝对坐标**。

### 16.2 底部斜切功能条 `FreeplayBottomBar`

屏幕底部一排 7 个斜切色块（仿 NovaFlare freeplay 底部那排）：

| 按钮 | 图标 | 动作 |
| --- | --- | --- |
| 返回 | `publicui/keys` | `goBack()` |
| 选项 | `publicui/themes` | `OptionsState`（走 `switchToState()`） |
| 模组 | `publicui/mods` | `ModsMenu` |
| 角色 | `publicui/keys` | `tryOpenCharSelect()`（未解锁第二个角色时按钮仍显示，点了只播 cancel 音） |
| 编辑器 | `publicui/more` | `ChartEditorState`（`FEATURE_CHART_EDITOR` 未开时为不可用） |
| 重置 | `publicui/modsdown` | `resetCurrentSongScore()`：只删「本曲 + 本难度」那一个存档键 |
| 随机 | `publicui/search` | `openRandomSong()`：跳到第 0 行（随机胶囊）并确认 |

实现要点：

- 色块是**程序化画的平行四边形**（与 `SongMenuItem.rowMask()` 同一公式），白色剪影按
  `freeplay-bottom-bar:WxH:sN` 缓存在 `FlxG.bitmap` 里、`persist = true`，颜色靠 `sprite.color`。
  素材目录里**没有** `blank.png`，不要再去找贴图。
- 尺寸：`BTN_WIDTH 96 × BTN_HEIGHT 52`、`BTN_GAP 4`、`SLANT 12`，整排水平居中；
  `RESERVED_HEIGHT = 12 + 52 + 10 = 74`。
- `RESERVED_HEIGHT` 是三处收口的唯一来源：详情面板高度
  （`FlxG.height - NOVA_PANEL_Y - RESERVED_HEIGHT - 8`）、歌单滚动条底边距
  （`scrollbarBottomMargin()`）、触摸判定区 `capsuleHitbox.height`。
- 交互：`justReleased` + `TouchUtil.overlapsComplex(hit, funnyCam)`（和歌曲行同一个理由：
  开按不触发，也不算进「在歌单上按住拖动」）；可用门是
  `uiStateMachine.canInteract() && !searchBar.isOpen && subState == null`。
- 入场 `playEnter(0.08)`（整条从下方 44px 滑上来），`goBack()` 里 `playExit()`。
- 跨 State 的四个按钮统一走 `switchToState(next)`：`uiStateMachine → Exiting`、
  清 `FlxTween/FlxTimer.globalManager`、`FlatWipe.cancel()`、还原父状态 `persistentUpdate/Draw`，
  然后 `FlatWipe.leaveTo(next, 0.28)`（帘子盖满才切，`create()` 的重活发生在看不见的时候）。
- 分辨率变化：`FlxG.signals.gameResized` → `bottomBar.onResized()`，`destroy()` 里摘监听。

### 16.3 拖过列表顶部 = 返回

`updatePendingSelection()` 在落位提交之前判 `shouldOverscrollBack()`（`pendingSelection < 0`），
成立就直接 `goBack()`。触摸拖动和滚轮都只认下界 0，以前拽过顶会「卡在最上面不动」。

### 16.4 「一条歌曲行都看不到」的四条真因（第七轮）

现象：底部功能条、左侧详情面板、搜索框都在，但右侧行列表**整列空白**——不是错位，是没画。

按「从外到内」逐层排除后，实际（或必然）会命中下面四条，全部已修：

1. **相机 `scroll.y` 停在旧歌单的槽位**（`generateSongList`）。
   换歌单时只把 `curSelected` 归零，`curSelectedFloat` 还停在旧值（比如 30），而
   `cameraScrollTarget() = curSelectedFloat * rowStep` ⇒ 整列落到屏幕上方两千多像素处。
   `updateSelectionScroll()` 的第一帧会「拍到位」，但进场期间那一步同样要等状态机放行。
   修法：`generateSongList` 里与 `curSelected = 0` 一起写 `curSelectedFloat = 0` + `resetCameraFollow()`。

2. **裁剪被 `canInteract()` 挡在门外**（`cullOffscreenCapsules`）。
   `EnteringFreeplay` / `Exiting` 都不算可交互，但行是在 `create()`（进场期）里摆好的，
   那时 `visible` 还是构造时的 `false` ⇒ 进场整段「一条行都没有」。
   裁剪只是省渲染，**不能**用能否交互当闸门。

3. **子对象的相机与「正在画它的相机」不一致**（`SongItemGroup.drawCapsuleLayer`）。
   `draw()` 把每行当成一台相机来画，但行内每个 sprite 自己的 `_cameras` 是独立的；
   `_cameras == null` 时会退回 `FlxG.camera`（主菜单那台，带视差 scroll），
   `isOnScreen()` 于是用别人的 scroll 去判，整列被判定为不可见。
   现在每层确实用了「该行自己的相机」，必要时现场对齐。

4. **按层交叉绘制取错了层数上界**（`SongItemGroup.draw()`）。
   原来 `memberCount = capsulesToRender[0].length`，而 `members[0]` 是随机曲目那一行
   （`initRandom()` 路径与普通行不同）。取到偏小的值，后面的行从某层起就整行不画。
   现在取所有待画行的最大值（`drawCapsuleLayer` 内有越界兜底，放宽上界是安全的）。

另外加了两道兜底，让这类问题下次**自己说出来**：

- `FreeplayState.ensureVisibleRows()`（`layoutCapsulesForScroll()` 末尾调用）：
  只读检查「第一首歌本应出现在 `intendedY(1)` 那一行」是否落在视口内；掉出去就
  `FlxG.log.warn(...)` 记一条（同一条原因只记一次），并把相机/选中下标复位。
- `SongItemGroup.recycle()` 在行卡片模式下**不挂** `GaussianBlurShader` / `GlowFilter`：
  那几层每帧都被压成不可见，滤镜却照走离屏渲染，是列表卡顿的一大来源。

### 16.5 第八轮：截图上「只有顶部一条暗带、下面整列空白」

截图里的关键线索是**列表列顶部有一条横贯整列的暗带**，而「共 28 首」的字就在带子下面。
那正是 `createListFade()` 的 40 根条子，说明遮罩在画、行没在画。据此排到两条：

1. **`createListFade()` 的条子没挂 `funnyCam`。**
   行卡片挂在 `funnyCam` 上，遮罩是 `create()` 里后来 `add()` 的，默认落到 `FlxG.camera`
   （主菜单那台）。两个绘制通道的先后不由 `members` 顺序决定，一旦遮罩后画，就等于在整列上
   糊了一条最高 96% 不透明的黑带 —— 行全被盖住。现在 `listFade` 与它的每根条子都显式
   `cameras = [funnyCam]`。

2. **`targetPos.y` 从没被初始化过。**
   `cullOffscreenCapsules()` 与 `relayoutY()` 都读 `targetPos`，而 `generateSongList()` 只写了
   行的 `y`（`funnyMenu.y = intendedY(i+2) + 10`），`targetPos` 要到下一次
   `layoutCapsulesForScroll()` 才有值。任何先于布局跑到的裁剪，看到的 `targetPos.y` 还是构造时的
   0 ⇒ 整列被判到屏幕顶端之外、全部裁掉，**之后再没人翻回来**（`visible` 一旦 false，
   没有路径会把它设回 true）。
   现在 `generateSongList()` 同时写 `targetPos.y`，随机行按真实槽位补 `intendedY(1)`；
   裁剪也改成用**槽位算出来的** `intendedY(slot)`，不再依赖 `targetPos` 是否已经被写过。

配套的两条，防止同类问题再「永久」发生：

- `cullOffscreenCapsules()` 不再用 `targetPos`，改读 `intendedY(index + 1)`（纯函数，永远正确）。
- `ensureVisibleRows()` 改成**强制体检**（1 秒节流 + `requestListCheck()` 可提前唤醒）：
  逐行核对「按槽位算应该在屏内」的行，发现一台都没有就拍回相机，发现「该显示却被标成
  `visible = false`」就当场翻回来并记一条 `[Freeplay]` 警告。
  以前它是纯只读的，遇到「已经裁掉且没人翻回来」只能看着。

### 16.6 第九轮：「还是什么 item 都没有」——自带诊断 + 首次必定输出快照

用户第九轮仍报整列空白，并要求底部 blank 用 microui 资源、制作 basegame 包。

1. **底部功能条换 microui/freeplay 素材。** 七个按钮用 `button.png` 底片 +
   `back/setting/mod/character/edit/rest/random.png` 图标。图标是透明底黑剪影，
   **不能**用 `sprite.color` 染白（color 只乘 RGB，黑底乘什么都是黑），
   要逐像素改 RGB、保留 alpha（`BottomBarButton.recolor()`），按「文件名+颜色」缓存 `FlxGraphic`。
2. **basegame 包。** `python tools/basegame_pack.py apply` 生成 `mods/basegame/` 骨架。
   `verify` 报缺周/曲/角色/图片/songs 是**当前仓库结构的正常现象**：内容层已在独立模组，
   `assets/songs/spaghetti` 按脚本设计编进 exe，`assets/preload/data/characters/` 只有 README。
   空骨架包不是打包失败。
3. **体检移出受状态机限制的路径。** 原来 `ensureVisibleRows()` 只挂在 `layoutCapsulesForScroll()`
   末尾，而它在 `handleInputs()` 的 `uiStateMachine.canInteract()` 为 false（`EnteringFreeplay` /
   `Exiting`）时整段跳过 —— 恰恰在过场期间不跑。现在 `FreeplayState.update()` 里
   `super.update()` 之后无条件调用。
4. **`resetCameraFollow()` 非有限值防护。** `cameraScrollTarget()` 若因 `curSelectedFloat` /
   `rowStep` 变成 NaN / Infinity，`funnyCam.scroll` 会被写成 NaN ⇒ 整列永久出画。
   现在非有限时拍回 `(0,0)`。
5. **`dumpListSnapshot()` 首次必定输出。** 之前只在 `expected == 0` 时输出；若列表其实有行、
   只是被相机/绘制层挡住，就永远拿不到证据。现在 `generateSongList()` 结尾（歌单刚摆好、
   相机归位）必定输出一次「首次生成歌单」快照，`ensureVisibleRows()` 首次体检兜底一次，
   异常时按 `Date.now()` 间隔 2 秒补输出。快照含：scroll/zoom/选中下标/浮点位置/members/
   行步长，组与前十行的世界槽位/visible/alive/alpha/相机，第一首歌前 12 层的可见性与图形。
6. **`visible=false` 强制自愈。** `expected == 0` 时除拍回相机，还把前 10 个 `exists` 的行
   `visible/active = true` 再 `applyCullNow()`；跳过 `killMembers()` 留下的死行，避免闪旧歌单。

下次运行若仍空白，控制台必有 `[Freeplay] === 列表快照 ===`，可直接判断是相机、索引、
行位置还是绘制层的问题，不必再猜。

**补充（静态全链路 review 找到的确定 bug）**：`SongMenuItem.initRandom()` 把整行
`alpha = 0`，而 `initJumpIn()` / `forcePosition()` 只恢复 `capsule.alpha`（一个子对象），
从不恢复整行 `alpha`。`FlxSpriteGroup.alpha` 会下传给每一层 ⇒ 随机行永久全透明，
复用池里被退场淡出过的行也全透明（＝「随机胶囊看不见」「整列 item 空白」的直接原因之一）。
已在这两个入口补 `alpha = 1`。

复核确认自洽的链路：`create()` → `onDJIntroDone()`（dj=null 时必调）→ `generateSongList()`
→ 行 `initData()` → `initJumpIn`/`forcePosition`（`setVisibleGrp(true)` → `rowVisible=true`）
→ `updateLayout()` 写 `realX/realY` → `draw()` 落地 `x/y` → `SongItemGroup.draw()` 按层交叉画
→ `cullOffscreenCapsules()` 用 `intendedY(index+1)` 裁剪。`setVisibleGrp(false)` 只在构造时一次。

## 17. 仿 source-nf 修「行不出现 / 看不到滚动条」（2026-12-01）

### 17.1 source-nf 的列表模型（读 `source-nf/states/freeplayState/`）

目录里没有 `SongMenuItem`，对应物是 **`objects/song/SongRect.hx`**（`class SongRect extends FlxSpriteGroup`）。
它的滚动模型和 V-Slice 原版完全不同，四个要点：

1. **每行都是 State 的直接成员**：`var rect = new SongRect(...); add(rect); songGroup.push(rect); rect.camera = camSongs;`
   —— 没有「装进一个容器组再由容器批绘」这层。
2. **滚动值是一个 Float**：`FreeplayState.songPosiData`（初值 `720*0.3`）；
   `MouseMove(FreeplayState, 'songPosiData', [min, max], [[x0,x1],[y0,y1]])` 负责拖动 / 滚轮 / 惯性，
   归一化后 `Reflect.setProperty(follow, followData, target)` 写回。
3. **每行位置在事件里算、在 `draw()` 里落地**：
   `songMoveEvent()` → `songGroup[i].moveY(songPosiData + id * fixHeight * 0.97)` 算 `realY`；
   `SongRect.draw()` 只有三句：`this.x = realX; this.y = realY; super.draw();`。
   **`super.draw()` 一定会跑** —— 这是「行画得出来」的前提。
4. **裁剪就是 `visible/active`**：`updateSongVisibility()` 用 `rectOnScreen()`（相机 scroll + 行高）判定，
   只在状态变化时赋值。另外 `selectedBG`（`SkewRoundRect`，右缘 680×90、0.4 透明）是固定不动的
   选中高亮条，列表整体从它下面滚过去。

**它没有滚动条** —— 全仓 `grep -i scrollbar source-nf/*.hx` 只有控制台。滚动反馈只靠
「行本身在动 + 选中高亮条 + 惯性」。所以「仿 source-nf」能借的是**绘制/滚动模型**，
滚动条仍是我们自己的 UI。

### 17.2 真根因：批绘绕过了 `SongMenuItem.draw()`

`SongItemGroup.draw()` 原来是按层交叉批绘：`capsule.members[layer].draw()`。

而 `SongMenuItem.draw()` 是**唯一**两件事的发生地：

```haxe
override function draw():Void {
  if (!layoutSuspended) { this.x = realX; this.y = realY; }   // ① 位置落地
  if (ROW_MODE) syncRowLayerPositions();                      // ② 层钉回「组坐标+局部」
  super.draw();
}
```

批绘不调 `capsule.draw()` ⇒ ①② **一次都没执行过**：组坐标永远停在 `add()` 那一刻的初值，
`targetPos` / `selectShift` / `rowArcX` / 入场 `enterOffset` 全部无效；层坐标也不会跟着组走。
所以「整列行都看不到」不是相机、不是裁剪、不是 alpha —— 是**位置从来没被写进去**。

### 17.3 修法

- `SongItemGroup.draw()` 改回正常绘制：`super.draw()`；只为「选中行置顶」保留一个
  最小覆盖 —— 其余行按 `members` 顺序画，最后单独 `topCapsule.draw()` 一次
  （不能靠调 `members` 顺序，下标就是选中索引）。
- 滚动条：
  - 建的时候就画好 track / thumb 贴图（`graphic == null` + `visible = true` 等于这一帧什么都不画，
    而换高度的判据是「变化 > 1px」，首帧正好等于最小值就永远不出图）；
  - 可见判据从「`countLiving() >= 6` 且 `uiStateMachine.canInteract()`」改成
    「活着的行数 > 一屏能放下的行数」，**去掉 canInteract 闸门**（进场演出期间也得在）；
  - `updateSongScrollbarVisual()` 从 `handleInputs()` 挪到 `update()`（同上原因：
    `handleInputs` 在演出/子状态期间整段 return）；
  - 轨道 0x3DFFFFFF、滑块 0xF2FFFFFF，`FlxSpriteUtil.drawRoundRect` 画圆角。
- **位置兜底**：`layoutCapsulesForScroll()` 原来只由 `updateSelectionScroll()` 调，而后者在
  `handleInputs()` 里 ⇒ 进场演出 / 子界面 / 抽签期间一次都不跑，`targetPos` 停在歌单生成时的初值
  （`x` 还是 0），行先叠在左侧详情面板上，等能操作了才「啪」地滑到右列。
  现在 `update()` 里补了一句：`rouletteActive` 走 `updateSelectionScroll()`，否则只要
  `!uiStateMachine.canInteract()` 就调一次 `layoutCapsulesForScroll()`（只算视口附近十几行）。

## 18. 底片分工：底部条用 `button.png`，行卡片不用（2026-12-01）

### 18.1 `microui/freeplay/button.png` 的真实几何

- 600×400、RGBA（colortype 6），四角 `alpha = 0`（圆角外**是透明**的，所以相乘染色不会破坏圆角）。
- 有效图形只有 **`(35,90)-(564,335)` = 530×246**，四周一大圈全透明留白。
- 内部纯白 `(255,255,255,255)`，描边一圈 `(219,219,219,255)`，粗细约 10px。

⇒ **直接拉伸整张 600×400 会把可见圆角矩形缩成按钮中间约 1/3 大小**，看起来「背景比按钮小」。
「放大」的正确做法是：先裁掉透明留白，再用 `setGraphicSize()` 把 530×246 拉到按钮尺寸。

### 18.2 底部功能条（`FreeplayBottomBar`）

- 底片：`BottomBarButton.buttonGraphic()` → `FlxG.bitmap.add(Paths.image('microui/freeplay/button'))`
  → `trimTransparent()` → 静态缓存 + `persist = true`（否则 `purgeTextureCache()` 会把整条栏清成空白）。
- 渲染：`new FlxSprite(0,0,g)` + `setGraphicSize(width,height)`，**铺满命中区**，再 `block.color = spec.color`
  相乘染色（白底→主题色，灰描边→主题色暗调）。`antialiasing = true`。
- 圆角矩形不再斜切 ⇒ 图标 x 从 `(w - ICON)/2 + SLANT*0.5` 改回正中 `(w - ICON)/2`。
- 素材缺失：退回 `slantFill()` 程序化斜切（也染主题色），再退 `makeGraphic()` 纯色块，三档兜底。
- 删掉 `gradientButtonGraphic()` / `mixColor()` / `gradientCache`（渐变方案已废弃）。

### 18.3 歌曲行（`SongMenuItem`）**不再**用这张贴图

- `makeRowBackground()` 直接 `return makeRowArt(ROW_WIDTH, ROW_HEIGHT, color)`，即 `rowMask()` 画的
  770×64 平行四边形（`ROW_SLANT = 30`）。
- 理由：530×246（2.15:1）拉到 770×64（12:1）会把圆角压成直角、描边拉成 1px 细线，只剩一片糊色。
- 连带清掉的死代码：`rowButton()`、`rowButtonGraphic`、`rowButtonMissing`、`trimTransparent()`、
  `ROW_BUTTON_GROW_X/Y`（`placeRowLayer(rowBg, 0, 0)` 已无扩边）、`openfl.geom.Point` /
  `openfl.geom.Rectangle` import。
- `ROW_MASK_KEY` 从 `microui/freeplay/blank` 改成 `freeplay-row-mask`，只是 `FlxG.bitmap` 的注册名。

### 18.4 行卡片背后飘着旧胶囊大字（同日第二轮）

**现象**：每行卡片后面能看到 40px 的半透明旧歌名（`Biddle3` / `Waifu Forever!` 那种），
像是行卡片叠在一层老 UI 上。

**两个来源，都是「可见性回灌」**：

1. `setVisibleGrp(true)` 无条件把 `grpHide` 整组翻开。`grpHide` 里有 `songText`
   （`CapsuleText`，40px，就是那层大字）、`pixelIcon`、`cardCover`、`cardHalo`、`cardArtist` ——
   全是旧胶囊/旧卡片的东西，只是留着给老接口引用。行卡片模式下它们**永远不该可见**。
   现在整块用 `if (!ROW_MODE)` 包起来。
2. `FlxSpriteGroup.set_visible()` 会 `transformChildren(visibleTransform, Value)`，
   把 `visible` **下传给每一个 FlxSprite 子对象**。而 `cullOffscreenCapsules()` /
   `ensureVisibleRows()` 只写 `capsule.visible` ⇒ 滚出屏幕再滚回来的行，旧层全被点亮，
   又没有任何地方再把它们压回去。现在 `SongMenuItem` override 了 `set_visible`，
   变成可见时补一次 `hideLegacyMembers()` + `applyRowVisibility()`（构造期用 `rowBg` 当哨兵，
   因为 `super()` 里就会写一次 `visible`）。

**排查要点**：`grpHide` 里的精灵同时被 `add()` 进组、又登记进 `legacyMembers`。
所以「谁把它翻回来的」要看是**直接写子对象**（`hideLegacyMembers` 管得住）还是
**写组的 `visible`**（`FlxSpriteGroup` 下传，`hideLegacyMembers` 管不住）。

### 18.5 行小图标：两套素材，按歌曲类型分工（同日第三轮）

V-Slice 和 Psych 在 freeplay 里画的是**两张完全不同的图**：

| 来源 | 素材 | 取法 |
|---|---|---|
| V-Slice / 原版歌曲 | `images/freeplay/icons/<角色>pixel.png` + `.xml` 精灵图集 | 取 `idle*` 帧（没有取第 0 帧），按帧矩形裁 |
| Psych 模组歌曲 | `images/icons/icon-<角色>.png`（health icon） | `CharacterIconArt.getFrame()` 那套 |

判断依据：`FreeplaySongData.modFolder`（= `PsychModHandler.psychSongModFolder(songId)`）非空 ⇒ Psych 歌。

**原来的 bug**：`getFrame()` 里 health icon 的查找排在像素图集（第 5 步）前面，所以 V-Slice 歌
一旦角色数据里找得到 health icon，就永远走不到像素图集 —— 行里显示的是血条那张脸。
现在 `SongMenuItem.refreshRowIcon()` 先问 `CharacterIconArt.getFreeplaySpriteIcon()`，
拿不到才退回 `getFrame()`。

**为什么必须走 xml 而不是「宽 % 高」硬切**：`bfpixel` 的帧是 42×28，画布 119×56，
`width % height != 0`，按整数倍裁会切歪。图集里帧名是 `idle0001` / `confirm0001` 这种。

实测命名（构建目录里的 mods）：`qt` → `kbpixel` / `qtpixel`；`SKYREBORN` → `skypixel`；
`Vs Sky Redux` → `modskypixel` / `sky-annoyedpixel`。都等于「角色 id + `pixel`」。

### 18.6 同一套规则铺到详情面板 + `cardVisible` 的第三个回流口

- **详情面板**（`FreeplayDetailPanel.updateCharacterIcon()`）原本只走 `CharacterIconArt.getFrame()`，
  于是同一首歌「行里是像素图集、面板是血条那张脸」。现在和 `SongMenuItem.refreshRowIcon()`
  一样先问 `getFreeplaySpriteIcon()`（仅非 Psych 歌），拿不到才退回 `getFrame()`。
  另外缩放从写死 `THUMB_INNER × THUMB_INNER` 改成**按长边等比** —— 像素帧不是正方形
  （`bfpixel` 42×28），写死会把纵向拉长。
- **`cardVisible`**：`refreshCard()` 在 `initData()` 里会按它写 `cardCover.visible` /
  `cardArtist.visible`，而 `initData()` 是在 `setVisibleGrp(true)` **之后**跑的 ⇒
  光在 `setVisibleGrp` 里加 `!ROW_MODE` 闸门不够，旧封面还会被翻回来。
  现在赋值直接写 `cardVisible = value && !ROW_MODE`，两个消费点自动是 false。

## 19. 2026-12-01（第十二轮）：主题色 State + 歌曲 Lua 编辑器

### 19.1 主题色：只保留一条真源

全项目的「主题色」只有 `Preferences.accentColor`（落盘 `Save.options.accentColor`）。
它的 setter 会同时改 `Constants.COLOR_ACCENT`（游戏内 HUD）和 `FlatUI.ACCENT/_SOFT`
（设置 / Mod 菜单 / 编辑器这类扁平界面），所以新界面**不许**再自己存一份当前色。

- `ui/theme/ThemePresets.hx`：9 个预设（蔚蓝/薄荷/琥珀/珊瑚/樱粉/紫罗兰/青柠/绯红/极简）
  + `barPalette()`。派生色自己算 HSV，不用 `FlxColor.getHSB` —— 那个 API 的色相单位
  （0..360 vs 0..1）在不同 flixel 版本不统一，用错了是静默失效（转 26° 结果一点没变）。
- `ui/theme/ThemeState.hx`（`FlatUIState`）：
  - **换强调色不重建界面**：只改预览控件的 `customStyle` + `FlatUI.repaint()`。重建会丢滚动位置和焦点。
  - **换明暗才重建**：整套调色板都变了，已烤进 `customStyle` 的旧颜色改不过来 ⇒
    `FlxTimer.wait(0, () -> FlxG.resetState())`（当场 reset 会拆掉正在派发点击的根组件，
    OptionsState 的主题行同款延时）。返回目标记在静态 `lastReturnTo`，否则重建后回主菜单。
  - 键盘 ←/→ 切预设并 `scrollTo`，Esc 返回。
- 入口两个：选歌底栏第 6 颗「主题」、设置 → 图形 → 主题色（`switchOutTo`）。
- `FreeplayBottomBar` 新增可选 `palette`：传 `ThemePresets.barPalette(Preferences.accentColor)`
  时整排改成主题派生色；派生色只有 RGB，`resolvePalette()` 负责补 `0xFF` alpha
  （不补会整条透明）。不传则退回原来那 8 个固定色。

**坑：`FlatUI.row()` 是垂直堆叠的 `Box`。** 一行多列（色卡 + 名称 + 色值）必须自己套一个
`HBox`（`percentWidth/Height = 100` + `verticalAlign = 'center'`），直接 `row.addComponent()`
会变成上下排 —— 行高 44/54 直接把下半截裁掉。`makeScriptRow()` 同样踩过。

### 19.2 歌曲 Lua 编辑器（`SongLuaEditorState`）

底栏「编辑器」从谱面编辑器改成「改这首歌运行的 Lua」。谱面编辑器仍有 `InitState` 与
暂停菜单两个入口，不算丢功能。

作用域（`SongLuaScope`）：

| 分组 | 目录 | 生效范围 |
| --- | --- | --- |
| 本曲脚本 | `<mod>/data/<song>/**` | 只有这首歌 |
| 共享脚本 | `<mod>/data/script.lua` | 该 mod 所有歌 |
| 模组全局 | `<mod>/scripts/**` | 该 mod 所有歌 |
| MicroMod | `<micromod>/lua/` | 启用它的所有歌 |

- 目录名必须走 `PsychLuaManager.songFolders()`（本轮从 private 改成 **public**）。
  Psych 用 `formatToSongPath`（保留括号），V-Slice id 是 `slugify` 结果，两者对同一首歌
  可能不同；自己拼 `data/$songId` 会在「歌名带括号/下划线」的模组上什么都找不到。
  编辑器看到的目录必须和运行时加载的目录**完全一致**，否则「编辑器说没有、游戏里在跑」最难查。
- 舞台 / 角色 / 事件脚本**不在**列表里：它们跟舞台和事件走，不是"这首歌的"。
- 「新建脚本」直接建 `song.lua` / `song2.lua`…（`SongLuaScope.newScriptPath`），不弹输入框
  （文本区是 flixel 对象，盖在 HaxeUI 之上，弹窗会被挡掉）。模板只有注释，不预置空回调。
- 保存 = 就地覆盖 + 同目录留 `.bak`（`.bak` 不是 `.lua`，Psych 不会加载）。写完调
  `PsychLuaScriptIndex.refresh()`，否则全局编辑器看不到新文件。
- **不是热重载**：脚本在 `PlayState` 创建时一次性加载，保存后要重新进歌才生效，状态行写明了。
- 未保存保护沿用全局编辑器：不弹框，先拒绝一次并提示，第二次才丢弃。
- 语法检查抽到 `modding/psych/PsychLuaSyntax.hx`（两个编辑器共用）。关键点仍是
  **按字节长度**传给 `luaL_loadbuffer` —— 中文注释按字符数传会把尾部截断，误报语法错误。

### 19.3 校验

三端 `haxe export/{release/windows,debug/windows,release/android}/haxe/*.hxml --no-output`
全部通过（无 ERROR）。未启动游戏、未跑 `lime build`。

## 20. 2026-12-01（第十四轮）：`Cannot queue … This sprite was destroyed.` 崩溃

### 20.1 崩溃现场

`export/release/windows/bin/logs/crash-2026-12-01-12-23-52.log`：

```
Flixel Current State: funkin.ui.mainmenu.MainMenuState
Cannot queue text9084. This sprite was destroyed.     ← FlxCamera.hx#608
  FunkinCamera.hx#265 → FlxCamera.hx#771 → FunkinCamera.hx#212
  FlxText.hx#1086(drawComplex) → FlxSprite.hx#827(draw) → FlxText.hx#1047(draw)
  MenuList.hx#574 → FlxGroup.hx#180 ×2 → FlxState.hx#112 → FlxSubState.hx#83 → FlxState.hx#109
```

读法：主菜单上**开着子状态**（`MainMenuState` 唯一带 `TextMenuList` 的子状态是
`DebugMenuSubState`，`MainMenuState.hx:1662`）→ `TextMenuList` → `MenuTypedItem.draw()`。
也就是说崩的是**调试菜单里某一项自己的文字贴图**，不是选歌界面。

### 20.2 为什么会丢

`FlxText` 的每一串字都是一张独立 `FlxGraphic`（key = `text`、`text1`、`text2`…），而这张贴图
**不是由这个 `FlxText` 独占的**，有三条路径会把它从别人脚下抽走：

1. `FlxG.bitmap.clearCache()` / `removeIfNoUse()` —— 按 `useCount` 归零判定；
2. `FlxText.regenGraphic()` 换尺寸时**直接** `oldGraphic.destroy()`，不看还有没有别的持有者；
3. `MenuTypedItem.setEmptyBackground()` 原来用 `makeGraphic(1, 1, 0x0)`（默认 `Unique = false`），
   key 是 `1x1:0` —— **所有**「只显示 label」的文本项共用同一张底片，任何一项
   `regenGraphic()` 换尺寸就会把它销毁，剩下的项全持有一张死图。

`useCount` 只在 `FlxSprite.set_graphic()` 里加减，上面 2、3 两条都绕开了它 —— 计数和实际
持有者必然对不上。之后任何一次绘制都会在 `FlxCamera.startQuadBatch()` 里命中

```haxe
if (graphic.isDestroyed) throw 'Cannot queue ${graphic.key}. This sprite was destroyed.';
```

这是 `RuntimeException`，一路冒到 `FlxGame` ⇒ **整个进程退出**。

### 20.3 三层修法（从外到内）

| 位置 | 做法 | 作用 |
| --- | --- | --- |
| `FunkinCamera.drawPixels()` | `isFrameDestroyed(frame)` → 直接 `return` | 绘制阶段不再抛：少画这一批像素，不毙掉一局 |
| `MenuListItem.draw()` / `MenuTypedItem.draw()` | `repairTextGraphic()` | 贴图被回收就**就地重建**，文字下一帧照常出现 |
| `MenuTypedItem.setEmptyBackground()` | `makeGraphic(1, 1, 0x0, **true**)` | 底片不再共享，从源头断掉互杀 |

`FunkinMemory.purgeUnreferencedTextures()` 同时收紧：`isRuntimeBitmapKey()` 跳过
`text*` 与 `宽x高:颜色` 这两类**运行时共享位图**（资源 key 一定带 `/`，不会被误伤）。
它们本来就由 flixel 在 `useCount` 归零时自己摘掉，回收器再抢一次只会制造同一类崩溃。

### 20.4 自愈里必须记住的两件事

- **`MenuTypedItem` 不能一律「按文字重烤」**：它在 `setEmptyBackground()` 之后的底片是故意的
  1×1 透明图，重烤会让 16px 的底层文字从 42px 的 `label` 背后透出来。所以
  `rebuildLostGraphic()` 在这个子类里改成「再补一张 1×1 + 还原 `emptyWidth/emptyHeight`」。
- **重建前要先 `set_graphic(null)`**：否则 `regenGraphic()` 会去读那张已销毁贴图的
  `graphic.width`（`bitmap` 已经是 null）。`Reflect.setProperty(text,'graphic',null)` 是为了绕开
  属性 setter 上的非空约束。

### 20.5 顺带

- `DebugMenuSubState.create()`：`items.members[0]` 在所有条目被 `#if` 编译掉时是 `null`，
  直接读 `.x` 会崩在建界面第一步 —— 加了 `items.length > 0` 判断。
- 选歌底栏第五颗按钮文案 `编辑器` → **`Lua`**：它开的是 `SongLuaEditorState`（这首歌的运行
  脚本），谱面编辑器另有 `InitState` / 暂停菜单两个入口，名字上要能分开。

### 20.6 校验

三端 `haxe export/{release/windows,debug/windows,release/android}/haxe/*.hxml --no-output`
全部通过（无 ERROR）。未启动游戏、未跑 `lime build`。

## 21. 2026-12-01（第十五轮）：歌曲编辑器扩到 Lua + HScript + Shader + 谱面

### 21.1 需求与结论

「可以调整歌曲里运行的 lua 和 hxc 和 shader，不区分 psych 和 v-slice；歌曲编辑器可以修改
psych 的歌曲、事件、lua 和 shader；加入读取 hxs（`mods/YOURSELF/data/silly-billy/healthbar.hxs`）」

前两轮做的 `SongLuaScope` 只认 `.lua`，所以 `.hxs` / `.frag` / 谱面 JSON 在编辑器里根本
不可见 —— 这是本轮的主要改动。顺带把 `healthbar.hxs` 这类真实模组脚本**跑到一半就静默中断**
的一串兼容缺口补掉（否则「能读、能改、改了没效果」，等于没做）。

### 21.2 `SongLuaScope`：从「找 Lua」改成「找四类文件」

新 typedef `SongScriptEntry`（模块内，跨文件引用要显式
`import funkin.ui.freeplay.SongLuaScope.SongScriptEntry;`），比 `PsychLuaScriptEntry`
多一个 `kind`：

| `kind` | 扩展名 | 检查器 |
| --- | --- | --- |
| `KIND_LUA` | `.lua` | `PsychLuaSyntax.check`（`luaL_loadbuffer`，只解析不执行） |
| `KIND_HSCRIPT` | `.hx` `.hxs` `.hsc` `.hscript` `.hxc` | `HScriptSyntax.check`（`Parser.parseString`，同样只解析） |
| `KIND_SHADER` | `.frag` `.vert` | 括号配平（没有可用的本地 GLSL 编译器） |
| `KIND_CHART` | `.json` | `haxe.Json.parse` |

扫描范围（**不区分 Psych / V-Slice**）：

| 分组 | 目录 |
| --- | --- |
| 本曲脚本 / 谱面 | `data/<song>/**`、`data/songs/<id>/**`、`data/<song>.json` |
| 共享脚本 | `data/script.lua`、`data/global/**` |
| 模组全局脚本 | `scripts/**` |
| 自定义事件 | `custom_events/*.lua`、`data/events/*.hx` |
| MicroMod 脚本 | `lua/`（走索引）、`hxc/`、`shaders/`（`project.json` 可改名） |
| 模组 Shader | 每个启用 mod 的 `shaders/`、`shared/shaders/` |

三个不能再犯的点：

- 目录名走 `PsychLuaManager.songFolders()`（Psych 的 `formatToSongPath` 保留括号，
  V-Slice 的 id 是 `slugify` 结果），自己拼 `data/$songId` 会在「歌名带括号」的模组上全空。
- `.bak` 必须排除：备份是 `song.lua.bak`，`Path.extension` 给出的是 `bak`，
  但 `data/foo.lua.bak` 用「以 .lua 结尾」判断会漏进来。
- Shader 是**按名字全局解析**的（`PsychShader.resolve` → `PsychMods.readText('shaders/…')`），
  所以别的 mod 的 `shaders/` 也要列 —— 一首歌完全可能调用另一个 mod 的着色器。

### 21.3 编辑器界面

- 侧栏加一排种类过滤（全部 / Lua / HScript / Shader / 谱面）。切换只改
  `customStyle` + `FlatUI.repaint()`，不重建按钮行 —— 重建会丢焦点。
- 每行名字后面一个单字母色块（L 绿 / H 蓝 / S 紫 / J 黄）。
- 「新建」跟着过滤走：停在 HScript 页签上建 `song.hxs`，其余建 `song.lua`。
  谱面 / Shader 没有"空模板"的意义，一律退回 Lua。
- 「检查语法」按 `kind` 分派，不再固定走 Lua 检查器（那会把每个 `.hxs` 都报成一堆假错）。

### 21.4 `healthbar.hxs` 为什么原来不生效（顺带修的兼容缺口）

`psychlua.log` 里只有一行 `[HScript] error: Null Function Pointer -- code: Paths.clearUnusedMemory();`
和 `[HScript] healthbar.hxs: loaded (YOURSELF)` —— 加载成功、但 `onCreatePost` 中途断了，
所以自定义血条只画了一部分或者完全不出来。逐个补：

| 缺口 | 修法 |
| --- | --- |
| `Paths.clearUnusedMemory()` 不存在 | `Paths` 新增 `@:keep` 的同名方法（清贴图，不动音频） |
| `LEFT_TO_RIGHT` / `RIGHT_TO_LEFT` / … 未定义 | `HScriptScript.seed()` 注入 `FlxBar` + 8 个方向常量（Psych 把它们当全局变量） |
| `add()` / `remove()` / `insert()` 未定义 | `HScriptScript.stageOp()` 三个 var-args 包装（`game.add` 在 hxcpp 上不是可调用引用） |
| `ClientPrefs` 缺失 | `seed()` 末尾并入 `PsychHScript.buildSeed()` 里**还没有**的键 |
| `ClientPrefs.downScroll` 恒 `null` | shim 补 `downScroll`（0.6 写法）与 `data.downScroll`（0.7 写法） |
| `game.scoreTxt` 为 `null` | `PlayState` 新增真实字段 `scoreTxt`，与 `scoreText` 指向同一个 `FlxText` |

`scoreTxt` 用**真实字段**而不是 `get/set` 属性：hxcpp 的 `Reflect.getProperty` 对属性访问器
不可靠（`PsychInterp` 里为 `members` 已经踩过一次），而两个字段指向同一个对象时
`game.scoreTxt.y += 20` 改的就是那块 `FlxText`。

### 21.5 校验

三端 `haxe export/{release/windows,debug/windows,release/android}/haxe/*.hxml --no-output`
全部通过（无 ERROR）。未启动游戏、未跑 `lime build`。

## 22. 2026-12-01（第十六轮）：选择本曲运行的 Lua / HScript / Shader，跨模组混用

### 22.1 需求与边界

「选择歌曲内运行的 lua 和 hxc 和 shader 等，可以是其他模组混用」。

引擎原来的加载规则是**写死**的：本曲 mod 的 `data/<song>/**`、`data/script.lua`、
舞台 / 角色 / 事件脚本、`runsGlobally` 模组的 `scripts/**`、MicroMod 的 `lua/` `hxc/`。
玩家唯一的旋钮是「换掉整个模组」。这一轮加的是**逐文件**的旁路 + **跨模组借用**。

编辑器（§21）改的是文件内容，这一层改的是**范围**，所以是独立界面、独立入口：
选歌底栏第 6 颗 **「脚本」**。

### 22.2 数据模型：`modding/script/SongScriptPlan.hx`

| 概念 | 内容 |
| --- | --- |
| 歌曲键 | **只有 songId**（小写） |
| 文件键 | `模组目录名|mod 内相对路径`（如 `YOURSELF|data/silly-billy/healthbar.hxs`） |
| 静音表 `mute` | 本曲不加载的文件 |
| 追加表 `extra` | 本曲额外加载的文件（可以来自任何启用的模组） |
| `shaders` | shader 名字 → 文件键（同名 shader 的替换） |
| 落盘 | `mods/_song_scripts.json` |

两个决定性的选择：

- **歌曲键不带模组**。选歌界面拿的是 `FreeplaySongData.modFolder`，而进歌时
  `PsychMods.currentMod()` 对 V-Slice 模组的歌返回空串 —— 两边算出来的键不一样时，
  表现就是「改完没生效」。文件键里已经带了模组名，所以不同模组的同名歌曲共用一份清单是安全的：
  另一边的文件 `resolveKey()` 解析不到，自动失效。
- **落盘放在 `mods/` 根目录**，和 Lua 编辑器的 `.bak` 同理由：玩家能直接看、直接改、直接删，
  坏了也不会连带存档。写失败只记一行日志，不影响进歌。

### 22.3 运行时接管（三处，都是「单一入口」）

| 位置 | 作用 |
| --- | --- |
| `PsychLuaManager.loadScript()` | 解析出绝对路径后查 `isMuted()`，命中就 `reportLua('MUTED', …)` 并跳过 |
| `HScriptScriptManager.loadAbsolute()` | 同上（`load()` 现在只是 `resolve()` + 转交） |
| `PsychShader.resolve()` | 先查 `shaderOverridePath(name)`，命中就读指定文件（`readChosen()` 连同名 `.frag`/`.vert` 一起找） |

`loadScript()` / `load()` 都拆出了**按绝对路径加载**的 `loadAbsolute()`：追加脚本来自别的模组时，
那个模组可能根本不在 Psych 的搜索顺序里，只能按路径直读。这就是「混用」的实现点。

装载时机全部收在 `PsychLuaManager.beginForSong()` 开头：

```haxe
SongScriptPlan.begin(songId, PsychMods.currentMod());
PsychShader.clear();   // shader 缓存只按名字索引，不清会把上一首的覆盖带过来
```

`PlayState.destroy()` 里 `SongScriptPlan.end()`：清单只对刚结束的那首歌有效，
不撤销的话回到选歌界面加载的全局脚本会被上一首的规则过滤。

`MUTED` 在 Lua 报告里单独计数（`合计: N 加载成功, K 被本曲关闭, M 未找到, F 加载失败`），
不混进「未找到」——那是两件完全不同的事。

### 22.4 界面：`ui/freeplay/SongScriptSelectState.hx`

- 候选来自 `SongLuaScope.listAll()`：**所有启用模组**的 `scripts/`、`data/global/`、
  `data/events/`、`custom_events/`、`shaders/`、本曲目录，以及 MicroMod 的 `lua/` `hxc/` `shaders/`
  （目录名走 `folderNames()`，不硬编码）。谱面 JSON 被剔掉：它不是「运行」的东西。
- 「本曲默认」由 `SongLuaScope.list()` 判定 —— 那正是运行时规则的镜像，
  自己再写一遍迟早走偏，表现成「显示为默认、实际没加载」。
- 点击语义按行性质分流：默认脚本 → 静音/取消静音；其它模组的脚本 → 追加/移除；
  Shader → 指定这个名字用哪个文件（同一个 stem 的 `.frag`/`.vert` 只留一行）。
- 种类过滤只改 `customStyle` + `repaint`，不重建按钮行（重建丢焦点）。
- 底栏 9 颗按钮：`ThemePresets.barPalette()` 的色相偏移同步加到 9 个，
  少一个最后一颗会退回写死的紫色，看起来像掉色。

### 22.5 必须写进界面的两个事实

- **不是热重载**：脚本在 `PlayState` 创建时一次性加载，改完要重进这首歌。
- **素材仍按本曲模组找**：借来的脚本能调引擎 API，但它 `Paths.image('x')` 之类解析的是
  这首歌所属模组的资源。跨模组混用主要是逻辑 / 数值 / HUD 补丁，不是整套资源搬家。

### 22.6 校验

三端 `haxe export/{release/windows,debug/windows,release/android}/haxe/*.hxml --no-output`
全部通过（无 ERROR）。未启动游戏、未跑 `lime build`。
