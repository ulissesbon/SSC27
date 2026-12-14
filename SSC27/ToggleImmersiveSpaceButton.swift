//
//  ToggleImmersiveSpaceButton.swift
//  SSC27
//
//  Created by Ulisses Bonfim on 07/12/26.
//

import SwiftUI
import ARKit
import UIKit

struct ToggleImmersiveSpaceButton: View {

    @Environment(AppModel.self) private var appModel

    @Environment(\.dismissWindow) private var dismissWindow
    @Environment(\.openWindow) private var openWindow
    
    @Environment(\.dismissImmersiveSpace) private var dismissImmersiveSpace
    @Environment(\.openImmersiveSpace) private var openImmersiveSpace
    
    @Environment(\.openURL) private var openURL

    @State private var permissionSession = ARKitSession()
    @State private var showsHandPermissionAlert = false

    var body: some View {
        Button {
            Task { @MainActor in
                switch appModel.immersiveSpaceState {
                    case .open:
                        appModel.immersiveSpaceState = .inTransition
                        openWindow(id: "main-window")
                        await dismissImmersiveSpace()
                        // Don't set immersiveSpaceState to .closed because there
                        // are multiple paths to ImmersiveView.onDisappear().
                        // Only set .closed in ImmersiveView.onDisappear().

                    case .closed:
                        appModel.immersiveSpaceState = .inTransition

                        let authorization = await permissionSession.requestAuthorization(
                            for: [.handTracking]
                        )

                        guard authorization[.handTracking] == .allowed else {
                            appModel.immersiveSpaceState = .closed
                            showsHandPermissionAlert = true
                            return
                        }
                        switch await openImmersiveSpace(id: appModel.immersiveSpaceID) {
                            case .opened:
                                // Don't set immersiveSpaceState to .open because there
                                // may be multiple paths to ImmersiveView.onAppear().
                                // Only set .open in ImmersiveView.onAppear().
                                dismissWindow(id: "main-window")

                            case .userCancelled, .error:
                                // On error, we need to mark the immersive space
                                // as closed because it failed to open.
                                fallthrough
                            @unknown default:
                                // On unknown response, assume space did not open.
                                appModel.immersiveSpaceState = .closed
                        }

                    case .inTransition:
                        // This case should not ever happen because button is disabled for this case.
                        break
                }
            }
        } label: {
            Text(appModel.immersiveSpaceState == .open ? "Leave Experience" : "Start Experience")
        }
        .disabled(appModel.immersiveSpaceState == .inTransition)
        .animation(.none, value: 0)
        .fontWeight(.semibold)
        .alert(
            "Permita o acesso às mãos",
            isPresented: $showsHandPermissionAlert
        ) {
            Button("Abrir Ajustes") {
                guard let url = URL(
                    string: UIApplication.openSettingsURLString
                ) else {
                    return
                }

                openURL(url)
            }

            Button("Agora não", role: .cancel) {}
        } message: {
            Text(
                """
                Para abafar o triângulo com a mão esquerda, \
                permita o acesso aos movimentos das mãos nos Ajustes. \
                Depois, volte e toque em Start Experience.
                """
            )
        }
    }
}
