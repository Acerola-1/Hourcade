import SwiftUI
import WidgetKit

private extension AggregateStyle {
    var previewSize: CGSize {
        isMedium ? CGSize(width: 329, height: 155) : CGSize(width: 704, height: 344)
    }
}

struct WidgetPreviewPage: View {
    @Environment(\.locale) private var locale
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Binding var style: AggregateStyle
    let navigate: (AggregateStyle) -> Void
    let openLink: (URL) -> Void
    @State private var large: AggregateStyle = .heroNoValue
    @State private var medium: AggregateStyle = .mini
    @State private var selectedID: String?
    @State private var paused = false
    @State private var instructions = false
    @State private var systemAppearance = NSApplication.shared.effectiveAppearance
    @State private var sources = WidgetSnapshots(steam: nil, nintendo: nil, playStation: nil)
    @State private var rendered: [AggregateStyle: WidgetResolvedContent] = [:]
    @State private var optionsByStyle: [AggregateStyle: WidgetDisplayOptions] = [:]
    @State private var savedByStyle: [AggregateStyle: WidgetDisplayOptions] = [:]
    @State private var configuring = false
    @State private var savedStyle: AggregateStyle?
    @State private var saveFailed = false
    @State private var previewDate = Date.now
    @State private var panel: NSPanel?

    private var choices: [AggregateStyle] { AggregateStyle.allCases.filter { $0.isMedium == style.isMedium } }
    private func options(for target: AggregateStyle) -> WidgetDisplayOptions {
        optionsByStyle[target] ?? savedByStyle[target] ?? WidgetDisplayOptions(singlePlatform: target.platform)
    }

    private var settings: Binding<WidgetDisplayOptions> {
        Binding(get: { options(for: style) }, set: { value in
            savedStyle = nil
            optionsByStyle[style] = value
            rendered[style] = value.resolve(sources, at: previewDate)
            selectedID = nil
            paused = false
            panel?.close()
        })
    }

    private var saved: WidgetDisplayOptions {
        savedByStyle[style] ?? WidgetDisplayOptions(singlePlatform: style.platform)
    }

    private var editable: Bool { style.platform == nil && !DemoLibrary.enabled }
    private var hasChanges: Bool { editable && options(for: style) != saved }
    private var scope: String {
        if let platform = style.platform { return platform.title }
        switch options(for: style).selection {
        case .all: return L10n.widget("All connected")
        case .selected(let ids):
            let titles = GamePlatform.allCases.filter(ids.contains).map(\.title)
            return titles.isEmpty ? L10n.tr("未选择平台") : titles.joined(separator: " · ")
        }
    }

    private func save() {
        guard hasChanges else { return }
        let value = options(for: style)
        do {
            try value.save(for: style, in: L10n.defaults)
            savedByStyle[style] = value
            optionsByStyle[style] = nil
            configuring = false
            savedStyle = style
            WidgetCenter.shared.reloadTimelines(ofKind: style.liveWidgetKind)
        } catch {
            saveFailed = true
        }
    }

    // 读取和汇总整库只在数据、样式或筛选变化时执行，避免轮换或鼠标事件重复排序。
    private func reloadPreviews() {
        sources = SyncCoordinator.shared.previewSources
        previewDate = .now
        selectedID = nil
        rendered = Dictionary(uniqueKeysWithValues: choices.map { option in
            (option, options(for: option).resolve(sources, at: previewDate))
        })
    }

    private func preview(for option: AggregateStyle) -> WidgetResolvedContent {
        rendered[option] ?? options(for: option).resolve(snapshot: .empty, at: previewDate)
    }

    private var resolved: WidgetResolvedContent { preview(for: style) }

    private var candidates: [FeaturedGame] {
        let result = resolved
        return result.recentGames.isEmpty ? result.snapshot.heroCandidates(at: previewDate) : result.recentGames
    }

    private var game: FeaturedGame {
        candidates.first { $0.identity == selectedID } ?? resolved.featuredGame
    }

    private var content: WidgetResolvedContent {
        let base = resolved
        guard let selectedID, let manual = candidates.first(where: { $0.identity == selectedID }) else { return base }
        return WidgetResolvedContent(snapshot: base.snapshot, recentGames: base.recentGames,
                                     featuredGame: manual, options: base.options)
    }

    private var rotates: Bool {
        style == .heroNoValue && options(for: style).rotatesBackground && candidates.count > 1
    }
    private var playing: Bool { rotates && !paused && !reduceMotion }

    var body: some View {
        let _ = locale
        ScrollView {
            VStack(alignment: .leading, spacing: 17) {
                HStack {
                    Picker(L10n.tr("组件尺寸"), selection: Binding(
                        get: { style.isMedium },
                        set: { style = $0 ? medium : large }
                    )) {
                        Text(L10n.tr("超大号")).tag(false)
                        Text(L10n.tr("中号")).tag(true)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(width: 184)
                    Spacer()
                    Button { instructions.toggle() } label: {
                        Label(L10n.tr("如何添加"), systemImage: "questionmark.circle")
                    }
                    .popover(isPresented: $instructions) { guide }
                    Button { configuring = false; showPanel() } label: {
                        Label(L10n.tr("桌面试摆"), systemImage: "macwindow.on.rectangle")
                    }
                    .help(L10n.tr("保持窗口打开即可拖动试摆，移入指针可关闭。"))
                    if style.platform == nil {
                        Button { configuring.toggle() } label: {
                            Label(L10n.tr(editable ? "组件设置" : "配置预览"), systemImage: "slider.horizontal.3")
                        }
                        .buttonStyle(.borderedProminent)
                        .popover(isPresented: $configuring) {
                            WidgetSettings(style: style, options: settings, changed: hasChanges, cancel: {
                                settings.wrappedValue = saved
                                configuring = false
                            }, save: save)
                        }
                    }
                }
                stage
                if editable {
                    HStack(spacing: 10) {
                        Label(scope, systemImage: "rectangle.on.rectangle")
                            .lineLimit(1).help(scope)
                        Spacer()
                        if hasChanges {
                            Text(L10n.tr("尚未保存")).foregroundStyle(.secondary)
                            Button(L10n.tr("撤销")) { settings.wrappedValue = saved }
                            Button(L10n.format("保存到 %@", style.letter), action: save)
                                .buttonStyle(.borderedProminent)
                        } else if savedStyle == style {
                            Label(L10n.format("已保存到 %@，等待桌面刷新", style.letter), systemImage: "checkmark.circle")
                        }
                    }
                    .font(.callout)
                    .frame(minHeight: 24)
                }
                HStack(spacing: 10) {
                    Text("\(style.letter)  \(style.title)").font(.title3.bold())
                    if rotates {
                        ForEach(candidates.prefix(5), id: \.identity) { item in
                            Button {
                                paused = true
                                select(item)
                            } label: {
                                GameArtwork(name: item.artworkName, role: .portrait, maxPixelSize: 88)
                                    .scaledToFill().frame(width: 24, height: 29)
                                    .clipShape(RoundedRectangle(cornerRadius: 5))
                                    .overlay(RoundedRectangle(cornerRadius: 6).inset(by: -2)
                                        .stroke(item.identity == game.identity ? Color.accentColor : .clear, lineWidth: 2))
                            }
                            .buttonStyle(.plain).help(item.title).accessibilityLabel(item.title)
                            .accessibilityAddTraits(item.identity == game.identity ? .isSelected : [])
                        }
                        if !reduceMotion {
                            Button { paused.toggle() } label: {
                                Image(systemName: paused ? "play.fill" : "pause.fill").frame(width: 24, height: 24)
                            }
                            .buttonStyle(.plain).accessibilityLabel(L10n.tr(paused ? "继续轮换" : "暂停轮换"))
                            .help(L10n.tr(paused ? "继续轮换" : "暂停轮换"))
                        }
                    }
                    Spacer(minLength: 0)
                }
                if !resolved.snapshot.hasData {
                    if case .selected = options(for: style).selection, style.platform == nil {
                        Button(L10n.tr("选择展示平台")) { configuring = true }
                    } else {
                        Button { navigate(style) } label: {
                            Label(L10n.tr("连接账号"), systemImage: "person.badge.plus")
                        }
                    }
                }
                Divider()
                HStack(alignment: .top, spacing: 12) {
                    ForEach(choices) { option in
                        Button { style = option } label: {
                            VStack(spacing: 8) {
                                WidgetRendering(style: option, content: preview(for: option))
                                    .aspectRatio(option.previewSize, contentMode: .fit)
                                    .overlay(RoundedRectangle(cornerRadius: 6).inset(by: -3)
                                        .stroke(option == style ? Color.accentColor : .clear, lineWidth: 2))
                                Text("\(option.letter)  \(option.title)")
                                    .font(.callout.weight(option == style ? .semibold : .regular))
                                    .foregroundStyle(option == style ? .primary : .secondary)
                                    .lineLimit(1).minimumScaleFactor(0.8)
                            }
                            .contentShape(Rectangle())
                            .accessibilityElement(children: .ignore)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("\(option.letter) \(option.title)")
                        .accessibilityAddTraits(option == style ? .isSelected : [])
                    }
                }
                .padding(.horizontal, 3)
            }
            .frame(maxWidth: 980).frame(maxWidth: .infinity)
            .padding(.horizontal, 26).padding(.vertical, 20)
        }
        .navigationTitle(L10n.tr("桌面组件"))
        .onAppear {
            if !DemoLibrary.enabled {
                for item in AggregateStyle.allCases {
                    savedByStyle[item] = .saved(for: item, in: L10n.defaults)
                }
            }
            reloadPreviews()
            remember(style)
        }
        .alert(L10n.tr("保存失败，请重试"), isPresented: $saveFailed) {}
        .task(id: savedStyle) {
            guard savedStyle != nil else { return }
            do { try await Task.sleep(for: .seconds(5)) } catch { return }
            savedStyle = nil
        }
        .onChange(of: style) { _, next in remember(next) }
        .onReceive(NotificationCenter.default.publisher(for: SteamWidgetStore.didChange)) { _ in
            reloadPreviews()
            panel?.close()
        }
        .task(id: playing) {
            while playing && !Task.isCancelled {
                do { try await Task.sleep(for: .seconds(8)) } catch { return }
                let pool = candidates
                guard pool.count > 1 else { continue }
                let index = pool.firstIndex { $0.identity == game.identity } ?? 0
                select(pool[(index + 1) % pool.count])
            }
        }
        .onDisappear { panel?.close() }
    }

    private var previewURL: URL {
        if options(for: style).singlePlatform == nil,
           case .selected = options(for: style).selection,
           let url = WidgetDisplayOptions.platformsURL(resolved.snapshot.connectedPlatforms.map(\.platform)) {
            return url
        }
        return style.widgetURL
    }

    private func remember(_ choice: AggregateStyle) {
        selectedID = nil
        paused = false
        if rendered[choice] == nil { reloadPreviews() }
        if choice.isMedium { medium = choice } else { large = choice }
        panel?.close()
    }

    private func select(_ item: FeaturedGame) {
        withAnimation(reduceMotion ? nil : .easeInOut(duration: 0.45)) { selectedID = item.identity }
    }

    private var stage: some View {
        ZStack {
            // 预览模拟桌面，即使窗口单独指定了外观，也跟随 macOS。
            Color(white: systemAppearance.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? 0.13 : 0.9)
                .onReceive(NSApplication.shared.publisher(for: \.effectiveAppearance)) { systemAppearance = $0 }
            WidgetRendering(style: style, content: content)
                .aspectRatio(style.previewSize, contentMode: .fit)
                .frame(maxWidth: style.previewSize.width, maxHeight: style.previewSize.height)
                .shadow(color: .black.opacity(0.3), radius: 14, y: 9)
                .padding(24)
        }
        .aspectRatio(1.95, contentMode: .fit)
        .frame(maxHeight: 420)
        .frame(maxWidth: .infinity)
        .clipShape(RoundedRectangle(cornerRadius: 20))
    }

    private var guide: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L10n.tr("添加到桌面")).font(.title2.bold())
            Text("1.  " + L10n.tr("右键点按桌面空白处，选择“编辑小组件”。"))
            Text("2.  " + L10n.tr("搜索 Hourcade。"))
            Text("3.  " + L10n.format("找到“%@”，拖到桌面。", "\(style.letter) \(style.title)"))
            if editable {
                Text(L10n.format("已有经典 %@？点“组件设置”后保存，无需重新添加。", style.letter))
            }
            if !DemoLibrary.enabled {
                Divider()
                Text(L10n.tr("同款组件想显示不同平台？")).font(.headline)
                Text(L10n.format("添加“%@”，再右键点它，选择带组件名称的编辑项。", L10n.widget(style.isMedium ? "Custom medium widget" : "Custom large widget")))
                Text(L10n.tr("“编辑小组件…”只打开系统组件库。")).foregroundStyle(.secondary)
            }
            if DemoLibrary.enabled {
                Text(L10n.tr("演示版只支持试摆。系统小组件由正式版提供，使用你的真实账号。"))
                    .foregroundStyle(.secondary)
            }
        }.padding(22).frame(width: 364)
    }

    /// 试摆使用独立的临时窗口，不写桌面布局，也不修改 WidgetKit 配置。
    private func showPanel() {
        panel?.close()
        let size = style.previewSize
        let window = NSPanel(contentRect: CGRect(origin: .zero, size: size),
                             styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.isOpaque = false
        window.backgroundColor = .clear
        window.isMovableByWindowBackground = true
        window.level = .floating
        window.hidesOnDeactivate = false
        window.hasShadow = true
        window.contentView = NSHostingView(rootView: FloatingPreview(style: style, content: content, target: previewURL,
            dismiss: { [weak window] in window?.close() },
            open: { [weak window] destination in
                window?.close()
                openLink(destination)
            }))
        if let screen = NSApp.keyWindow?.screen ?? NSScreen.main {
            let bounds = screen.visibleFrame.insetBy(dx: 20, dy: 20)
            window.setFrameTopLeftPoint(.init(x: bounds.maxX - size.width, y: bounds.maxY))
        }
        window.orderFrontRegardless()
        panel = window
    }
}

private struct WidgetRendering: View {
    let style: AggregateStyle
    let content: WidgetResolvedContent

    var body: some View {
        GeometryReader { proxy in
            let size = style.previewSize
            let scale = min(proxy.size.width / size.width, proxy.size.height / size.height)
            AggregateCard(style: style, content: content)
                .frame(width: size.width, height: size.height)
                .background(WidgetPalette.ink)
                .clipShape(RoundedRectangle(cornerRadius: style.isMedium ? 18 : 24))
                .scaleEffect(scale, anchor: .topLeading)
                .frame(width: size.width * scale, height: size.height * scale, alignment: .topLeading)
        }
    }
}

private struct FloatingPreview: View {
    let style: AggregateStyle
    let content: WidgetResolvedContent
    let target: URL
    let dismiss: () -> Void
    let open: (URL) -> Void
    @State private var hovering = false

    var body: some View {
        WidgetRendering(style: style, content: content)
            .frame(width: style.previewSize.width, height: style.previewSize.height)
            .contentShape(Rectangle())
            .environment(\.widgetLinksEnabled, true)
            .environment(\.openURL, OpenURLAction { url in
                guard url.scheme == "hourcade" else { return .discarded }
                open(url)
                return .handled
            })
            .gesture(WindowDragGesture())
            .overlay(alignment: .topTrailing) {
                if hovering {
                    HStack {
                        Button { open(target) } label: { Image(systemName: "arrow.up.forward.app") }
                            .help(L10n.tr("打开主界面"))
                        Button(action: dismiss) { Image(systemName: "xmark.circle.fill") }
                            .help(L10n.tr("关闭试摆"))
                    }
                    .buttonStyle(.plain).font(.title2).padding(8).background(.regularMaterial, in: Capsule()).padding(8)
                }
            }
            .onHover { hovering = $0 }
            .accessibilityAction(named: L10n.tr("关闭试摆"), dismiss)
    }
}

/// 编辑时只更新本窗口的草稿，保存后才通知 WidgetKit。
private struct WidgetSettings: View {
    let style: AggregateStyle
    @Binding var options: WidgetDisplayOptions
    let changed: Bool
    let cancel: () -> Void
    let save: () -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack {
                Text(DemoLibrary.enabled ? L10n.tr("配置预览") : "\(style.letter)  \(style.title)").font(.headline)
                Spacer()
                Button(L10n.tr("恢复默认")) {
                    options = WidgetDisplayOptions(singlePlatform: style.platform)
                }
                .buttonStyle(.link)
            }
            Text(DemoLibrary.enabled ? L10n.tr("演示版只支持试摆。系统小组件由正式版提供，使用你的真实账号。")
                 : L10n.format("保存后更新所有经典 %@，不影响自定义组件。", style.letter))
                .font(.callout).foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Picker(L10n.tr("展示平台"), selection: Binding(
                get: { options.selection == .all },
                set: { options.selection = $0 ? .all : .selected(Set(GamePlatform.allCases)) }
            )) {
                Text(L10n.tr("全部已连接")).tag(true)
                Text(L10n.widget("Selected platforms")).tag(false)
            }.pickerStyle(.segmented)
            if case let .selected(ids) = options.selection {
                ForEach(GamePlatform.allCases) { platform in
                    Toggle(isOn: Binding(get: { ids.contains(platform) }, set: { enabled in
                        var selected = ids
                        if enabled { selected.insert(platform) } else { selected.remove(platform) }
                        options.selection = .selected(selected)
                    })) {
                        HStack(spacing: 8) {
                            AccountPlatformMark(platform: platform, size: 20)
                            Text(platform.title)
                        }
                    }
                }
            }
            if style == .heroNoValue {
                Divider()
                Picker(L10n.tr("近期游戏数量"), selection: $options.recentCount) {
                    ForEach(WidgetRecentCount.allCases) { count in
                        switch count {
                        case .automatic: Text(L10n.tr("自动")).tag(count)
                        case .hidden: Text(L10n.tr("隐藏")).tag(count)
                        default: Text(String(count.rawValue)).tag(count)
                        }
                    }
                }
                Toggle(L10n.tr("显示近 14 天统计"), isOn: $options.showsFortnightStats)
                Toggle(L10n.tr("轮换背景"), isOn: $options.rotatesBackground)
            }
            if !DemoLibrary.enabled {
                Divider()
                HStack {
                    Spacer()
                    Button(L10n.tr("取消"), action: cancel)
                    Button(L10n.format("保存到 %@", style.letter), action: save)
                        .buttonStyle(.borderedProminent)
                        .disabled(!changed)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(18).frame(width: 350)
    }
}
