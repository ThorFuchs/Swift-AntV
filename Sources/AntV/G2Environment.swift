// SPDX-License-Identifier: Apache-2.0
import SwiftUI

extension EnvironmentValues {
    /// The renderer for ``G2View``s that don't name one in their initializer.
    @Entry var g2Renderer: G2Renderer? = nil
}

extension View {
    /// Uses a renderer for chart views in this view hierarchy.
    ///
    /// The renderer owns its own cache. A ``G2View`` uses
    /// this renderer unless its initializer names a renderer other than
    /// ``G2Renderer/shared``. Without this modifier, views use the shared renderer.
    ///
    /// - Parameter renderer: The renderer to use for descendant chart views.
    /// - Returns: A view whose chart views render with `renderer`.
    public func g2Renderer(_ renderer: G2Renderer) -> some View {
        environment(\.g2Renderer, renderer)
    }
}
