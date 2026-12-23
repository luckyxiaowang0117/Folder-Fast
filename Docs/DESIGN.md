# QuickFolderBar 设计说明

适用版本为 1.3.1。参见[使用与安装](../README.md)、[更新日志](../CHANGELOG.md)及[最初的开发任务书](../开发任务书.md)。任务书保留了最初的需求，本页描述当前实现。

## 用户入口

| 入口 | 主要操作 | 对应实现 |
| --- | --- | --- |
| 菜单栏面板 | 切换书签、逐层浏览、搜索和拖放 | [PopoverContentView](../QuickFolderBar/Views/PopoverContentView.swift) |
| 面板右键菜单 | 针对当前目录、文件或搜索结果操作 | [EnhancedMenu](../QuickFolderBar/Views/EnhancedMenu.swift) |
| 访达右键菜单 | 处理访达当前目录、单选和多选 | [FinderExtension](../FinderExtension/FinderSync.swift) |
| 齿轮 → 设置 | 调整外观、登录启动、菜单及磁盘授权 | [SettingsCenterView](../QuickFolderBar/Views/SettingsCenterView.swift) |

主程序使用 SwiftUI 的 MenuBarExtra 和窗口样式。面板为 760 × 500 pt，使用 32 pt 连续圆角与 AppKit 磨砂背景。独立设置窗口初始为 820 × 650 pt。应用可指定浅色、深色或跟随系统，访达菜单由系统绘制。

<img src="bookmarks.png" width="700" alt="书签下拉菜单与五个显示、排序按钮">

## 书签与浏览

用户选择文件夹后，主程序保存带安全作用域的书签。访问时解析书签，根据需要续期，并在操作期间持有授权。重命名书签仅改变显示名称。移除书签不删除磁盘文件。

[FolderStore](../QuickFolderBar/ViewModels/FolderStore.swift) 保存书签顺序、选中的书签及每个书签的显示和排序偏好。[BrowserViewModel](../QuickFolderBar/ViewModels/BrowserViewModel.swift) 维护导航路径。图标与列表共用文件数据。拖入操作在开始时记录目标目录，传输期间切换书签不会改变目标。

## 搜索范围与计数

搜索沿用 1.2.0 的逻辑。当前导航路径的最后一级是搜索起点。输入暂停 250 毫秒后，[SearchService](../QuickFolderBar/Services/SearchService.swift) 依次遍历其下的非隐藏目录，跳过符号链接，不进入文件包内部。名称命中优先展示，多个关键词必须在同一名称或同一份正文中全部出现。

| 界面计数 | 表示的内容 |
| --- | --- |
| 已扫描 | 目录遍历返回的条目数，包含文件和文件夹 |
| 已检查正文 | 进入正文检查流程的候选数，包含本地解析及可用索引检查 |
| 找到 | 按文件类型分组的匹配结果总数 |

名称遍历结束后，本地按块读取文本、按页读取 PDF，同时查询 Spotlight。索引查询限于当前路径，返回结果还要与遍历得到的候选路径核对。索引未命中时尝试直接读取不超过 8 MiB 的 DOCX。未索引、加密、损坏或无文本层的文档可能漏检。选择「仅文件名称」可以跳过正文检查，目录仍会完整遍历。

<img src="search-list.png" width="700" alt="按类型筛选搜索结果及正文摘要">

## 右键菜单与跨进程交互

主程序和 Finder Sync 扩展共同编译 [MenuKit.swift](../QuickFolderBar/Models/MenuKit.swift)，共享十项操作的定义、菜单顺序、可见性规则和目标目录数据。扩展单独签名，嵌入应用的 `Contents/PlugIns` 目录。

1. 主程序将菜单配置原子写入签名团队对应的 App Group。扩展观察配置目录，并响应挂载、卸载、卷改名和唤醒事件。
2. 扩展从访达获取本次选择。空白处、单选、多选、隐藏状态和只读卷会影响菜单内容。
3. 访达可能在回传点击事件时重建菜单项。扩展为每个可执行项分配独立的 `tag` 编号，并在进程内保存最近四次菜单的命令、选中文件、模板及目标位置。回调按编号查找原始指令，拒绝过期、未知或已关闭的操作。名称和路径由扩展直接写入剪贴板。
4. 其他操作在共享目录生成一次性请求，通过带随机标识的 URL 唤起主程序。URL 只携带请求编号。主程序检查请求时间、文件 URL 和操作开关，并删除已消费的请求。
5. [MenuOperations](../QuickFolderBar/Views/MenuOperations.swift) 调用系统应用选择、隔空投送和文件操作。所需目录未获得授权时，主程序提示用户选择相应目录。

<img src="menu.png" width="700" alt="右键菜单设置及模板排序">

## 磁盘与权限

[MenuCenter](../QuickFolderBar/Views/MenuCenter.swift) 管理授权、卷状态和书签同步。挂载卷的设备位置、卷标识、挂载路径和只读状态共同决定操作范围。连接到外部总线的固定介质 SSD 也纳入识别。访达扩展注册目录与沙盒读写权限分开处理。

重新连接时尝试解析已有授权并核对卷标识。若系统不提供稳定的卷标识，可能需要重新选择路径。只读挂载、文件系统差异、系统保护和第三方驱动均可能限制操作。软件不自动授予完全磁盘访问权限。

## 文件创建与移动

- 内置文档模板存放在 [Assets/Templates](../Assets/Templates)。导入自定义文件时另存副本。创建时检查名称和目标冲突。
- 隐藏与恢复使用文件系统属性。目录恢复面板排除点号文件和符号链接，不修改访达的全局显示偏好。
- [SafeTransfer](../QuickFolderBar/Services/MenuFiles.swift) 优先使用同卷重命名。跨卷操作先检查目录关系和容量，再暂存并校验目录结构、文件字节及部分关键扩展属性。提交前重新检查源和目标是否变化。
- 在不支持相关重命名标志的卷上，替换前暂时备份旧目标，失败时尝试恢复。跨盘移动完成校验后才将原件移入废纸篓。若无法移除原件，保留副本并提示用户。
- 重名默认保留两者。批量操作按项目执行，取消时清理当前暂存数据，已经完成的项目不会回滚。

## 构建与验证

Swift Package 定义 FolderCore、FolderUI、QuickFolderBar 和 FolderChecks。[构建脚本](../build.sh) 编译 Release 主程序，调用[扩展构建脚本](../build-extension.sh)，再按扩展、主程序的顺序签名。[打包脚本](../package-dmg.sh) 创建 DMG、签名、校验、挂载并模拟复制安装。

[沙盒自检](../check.sh) 使用独立应用标识及共享测试容器。[跨卷测试](../check-volumes.sh) 请传入可写的外置测试位置。访达内真实展示、系统登录和跨设备隔空投送需要在目标设备上单独验证。
