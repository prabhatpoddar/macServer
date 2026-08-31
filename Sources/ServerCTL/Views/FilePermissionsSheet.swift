import SwiftUI

struct FilePermissionsSheet: View {
    @EnvironmentObject var app: AppState
    @Environment(\.dismiss) var dismiss
    let file: RemoteFile
    let onDone: () -> Void
    
    @State private var uRead = true
    @State private var uWrite = true
    @State private var uExec = false
    
    @State private var gRead = true
    @State private var gWrite = false
    @State private var gExec = false
    
    @State private var oRead = true
    @State private var oWrite = false
    @State private var oExec = false
    
    @State private var ownerGroup = ""
    @State private var recursive = false
    @State private var busy = false
    
    var octalMode: String {
        let u = (uRead ? 4 : 0) + (uWrite ? 2 : 0) + (uExec ? 1 : 0)
        let g = (gRead ? 4 : 0) + (gWrite ? 2 : 0) + (gExec ? 1 : 0)
        let o = (oRead ? 4 : 0) + (oWrite ? 2 : 0) + (oExec ? 1 : 0)
        return "\(u)\(g)\(o)"
    }
    
    var body: some View {
        VStack(spacing: 16) {
            // Header
            HStack {
                Image(systemName: "lock.shield.fill")
                    .font(.title2)
                    .foregroundStyle(app.accent)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Permissions & Ownership")
                        .font(STT.monoSmBold)
                        .foregroundStyle(STT.zinc100)
                    Text(file.path)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc500)
                        .lineLimit(1)
                }
                Spacer()
            }
            .padding(.bottom, 4)
            
            Divider().background(STT.border)
            
            // Octal summary banner
            HStack {
                Text("Octal Mode:")
                    .font(STT.monoSm)
                    .foregroundStyle(STT.zinc400)
                Text(octalMode)
                    .font(STT.monoSmBold)
                    .foregroundStyle(app.accent)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 2)
                    .background(STT.zinc800)
                    .clipShape(RoundedRectangle(cornerRadius: 4))
                Spacer()
                if file.isDirectory {
                    Toggle("Apply Recursively (-R)", isOn: $recursive)
                        .toggleStyle(.checkbox)
                        .font(STT.monoXs)
                        .foregroundStyle(STT.zinc400)
                }
            }
            
            // Permissions Matrix
            VStack(alignment: .leading, spacing: 12) {
                Text("Access Control Bits (chmod)")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc400)
                
                HStack(spacing: 24) {
                    permColumn(title: "User (Owner)", r: $uRead, w: $uWrite, x: $uExec)
                    permColumn(title: "Group", r: $gRead, w: $gWrite, x: $gExec)
                    permColumn(title: "Others", r: $oRead, w: $oWrite, x: $oExec)
                }
                .padding(12)
                .background(STT.zinc900)
                .clipShape(RoundedRectangle(cornerRadius: 6))
                .overlay(RoundedRectangle(cornerRadius: 6).stroke(STT.zinc800, lineWidth: 1))
            }
            
            // Ownership
            VStack(alignment: .leading, spacing: 6) {
                Text("Owner / Group (chown)")
                    .font(STT.monoXs)
                    .foregroundStyle(STT.zinc400)
                
                TextField("e.g. www-data:www-data or root", text: $ownerGroup)
                    .textFieldStyle(.plain)
                    .font(STT.monoSm)
                    .padding(.horizontal, 10)
                    .frame(height: 30)
                    .background(STT.zinc900)
                    .overlay(RoundedRectangle(cornerRadius: 4).stroke(STT.zinc800, lineWidth: 1))
            }
            
            Spacer()
            
            // Actions
            HStack(spacing: 12) {
                STTButton(title: "Cancel", kind: .ghost) {
                    dismiss()
                }
                Spacer()
                STTButton(title: busy ? "Applying..." : "Apply Changes", symbol: "checkmark", kind: .primary, enabled: !busy) {
                    Task { await applyChanges() }
                }
            }
        }
        .padding(20)
        .frame(width: 440, height: 380)
        .onAppear {
            parseInitialMode()
        }
    }
    
    private func permColumn(title: String, r: Binding<Bool>, w: Binding<Bool>, x: Binding<Bool>) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(STT.monoXs.weight(.bold))
                .foregroundStyle(STT.zinc300)
            Toggle("Read (r)", isOn: r)
                .toggleStyle(.checkbox)
                .font(STT.monoXs)
            Toggle("Write (w)", isOn: w)
                .toggleStyle(.checkbox)
                .font(STT.monoXs)
            Toggle("Execute (x)", isOn: x)
                .toggleStyle(.checkbox)
                .font(STT.monoXs)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }
    
    private func parseInitialMode() {
        let m = file.mode.trimmingCharacters(in: .whitespaces)
        guard m.count >= 3, let val = Int(m.suffix(3), radix: 8) else { return }
        
        let u = (val >> 6) & 7
        let g = (val >> 3) & 7
        let o = val & 7
        
        uRead = (u & 4) != 0; uWrite = (u & 2) != 0; uExec = (u & 1) != 0
        gRead = (g & 4) != 0; gWrite = (g & 2) != 0; gExec = (g & 1) != 0
        oRead = (o & 4) != 0; oWrite = (o & 2) != 0; oExec = (o & 1) != 0
    }
    
    private func applyChanges() async {
        busy = true
        defer { busy = false }
        do {
            try await app.session.changePermissions(path: file.path, mode: octalMode, recursive: recursive)
            if !ownerGroup.trimmingCharacters(in: .whitespaces).isEmpty {
                try await app.session.changeOwnership(path: file.path, ownerGroup: ownerGroup.trimmingCharacters(in: .whitespaces), recursive: recursive)
            }
            app.log("Updated permissions for \(file.name) to \(octalMode)")
            app.showToast("Updated permissions to \(octalMode)")
            onDone()
            dismiss()
        } catch {
            app.showToast(error.localizedDescription, isError: true)
        }
    }
}
