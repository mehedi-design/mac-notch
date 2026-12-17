import SwiftUI

/// The banner that drops out of the notch when a notification arrives.
struct NotificationBanner: View {
    let item: NotifItem

    var body: some View {
        HStack(alignment: .center, spacing: 12) {
            AppIcon(bundleID: item.bundleID, size: 42)
                .shadow(color: .black.opacity(0.5), radius: 4, y: 2)
            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(item.appName.uppercased())
                        .font(.system(size: 9.5, weight: .semibold))
                        .kerning(0.6)
                        .foregroundStyle(Color.white.opacity(0.5))
                        .lineLimit(1)
                    Spacer(minLength: 4)
                    Text(NotificationRow.ago(item.date))
                        .font(.system(size: 10, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.45))
                }
                Text(item.headline)
                    .font(.system(size: 14, weight: .semibold))
                    .lineLimit(1)
                if !item.detail.isEmpty {
                    Text(item.detail)
                        .font(.system(size: 12.5))
                        .foregroundStyle(Color.white.opacity(0.75))
                        .lineLimit(2)
                        .truncationMode(.tail)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
        }
        .padding(.horizontal, 24)
        .padding(.top, 8)
        .frame(maxWidth: .infinity, alignment: .leading)
    }
}

struct AppIcon: View {
    let bundleID: String
    var size: CGFloat = 26

    var body: some View {
        Image(nsImage: NotificationFeed.icon(for: bundleID))
            .resizable()
            .interpolation(.high)
            .aspectRatio(contentMode: .fit)
            .frame(width: size, height: size)
    }
}

/// Bell in the open panel's header, with a count of new notifications.
struct NotificationBell: View {
    @ObservedObject var vm: NotchViewModel
    @EnvironmentObject var feed: NotificationFeed

    var body: some View {
        Button {
            vm.tab = .notifications
            feed.markRead()
        } label: {
            ZStack(alignment: .topTrailing) {
                Image(systemName: vm.tab == .notifications ? "bell.fill" : "bell")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(vm.tab == .notifications ? Color.white : Color.white.opacity(0.6))
                    .frame(width: 22, height: 22)
                if feed.unread > 0 {
                    Text(feed.unread > 9 ? "9+" : "\(feed.unread)")
                        .font(.system(size: 8, weight: .bold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 3.5)
                        .frame(minWidth: 13, minHeight: 13)
                        .background(Color.red, in: Capsule())
                        .offset(x: 5, y: -2)
                }
            }
        }
        .buttonStyle(.plain)
        .help("Notifications")
    }
}

/// The Notifications tab in the open panel.
struct NotificationsTab: View {
    @EnvironmentObject var feed: NotificationFeed
    @AppStorage("notchNotifications") private var enabled = true

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                Text("Notifications").font(.system(size: 13, weight: .semibold))
                if !feed.items.isEmpty {
                    Text("\(feed.items.count)")
                        .font(.system(size: 10, weight: .semibold)).monospacedDigit()
                        .padding(.horizontal, 6).padding(.vertical, 1)
                        .background(Color.white.opacity(0.12), in: Capsule())
                }
                Spacer()
                if !feed.items.isEmpty {
                    Button("Clear all") { feed.clear() }
                        .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.6))
                }
            }

            if !enabled {
                message("Notifications in the notch are off. Turn them on in Settings.")
            } else if feed.access == .needsFullDiskAccess {
                VStack(alignment: .leading, spacing: 8) {
                    Text("To show other apps' notifications here, NotchAll needs Full Disk Access. It only reads the Mac's notification list, and nothing leaves your Mac.")
                        .font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.7))
                        .fixedSize(horizontal: false, vertical: true)
                    HStack(spacing: 8) {
                        Button {
                            feed.openFullDiskAccessSettings()
                        } label: {
                            Label("Open Full Disk Access", systemImage: "lock.open.fill")
                                .font(.system(size: 11, weight: .semibold))
                                .padding(.horizontal, 10).padding(.vertical, 5)
                                .background(Color.blue.opacity(0.85), in: Capsule())
                        }
                        .buttonStyle(.plain)
                        Button("Check again") { feed.refresh() }
                            .buttonStyle(.plain).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.6))
                    }
                }
            } else if feed.access == .unavailable {
                message("This Mac's notification list couldn't be read.")
            } else if feed.items.isEmpty {
                message("New notifications from your apps will show here and drop out of the notch.")
            } else {
                ScrollView {
                    LazyVStack(spacing: 4) {
                        ForEach(feed.items) { item in
                            NotificationRow(item: item)
                                .contentShape(Rectangle())
                                .onTapGesture { feed.open(item) }
                                .contextMenu {
                                    Button("Open \(item.appName)") { feed.open(item) }
                                    Button("Copy text") {
                                        NSPasteboard.general.clearContents()
                                        NSPasteboard.general.setString([item.headline, item.detail]
                                            .filter { !$0.isEmpty }.joined(separator: "\n"), forType: .string)
                                    }
                                    Divider()
                                    Button("Remove") { feed.remove(item) }
                                }
                        }
                    }
                }
            }
        }
        .onAppear { feed.markRead() }
    }

    private func message(_ text: String) -> some View {
        Text(text).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.55))
            .fixedSize(horizontal: false, vertical: true)
    }
}

struct NotificationRow: View {
    let item: NotifItem

    var body: some View {
        HStack(alignment: .top, spacing: 9) {
            AppIcon(bundleID: item.bundleID, size: 26)
            VStack(alignment: .leading, spacing: 1) {
                HStack(spacing: 6) {
                    Text(item.headline).font(.system(size: 12, weight: .semibold)).lineLimit(1)
                    Spacer(minLength: 6)
                    Text(item.appName + " · " + Self.ago(item.date))
                        .font(.system(size: 10)).foregroundStyle(Color.white.opacity(0.45)).lineLimit(1)
                }
                if !item.detail.isEmpty {
                    Text(item.detail).font(.system(size: 11)).foregroundStyle(Color.white.opacity(0.68))
                        .lineLimit(2).truncationMode(.tail)
                }
            }
        }
        .padding(.horizontal, 8).padding(.vertical, 6)
        .background(Color.white.opacity(0.05), in: RoundedRectangle(cornerRadius: 9))
    }

    static func ago(_ d: Date) -> String {
        let s = Int(Date().timeIntervalSince(d))
        if s < 60 { return "now" }
        if s < 3600 { return "\(s / 60)m" }
        if s < 86400 { return "\(s / 3600)h" }
        return "\(s / 86400)d"
    }
}
