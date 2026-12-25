// SPDX-License-Identifier: Apache-2.0
import CartographyCore
import CartographyNaturalEarth
import CartographyProjection

/// One drawable item of the planar scene, already projected and clipped.
///
/// Areas carry their fill (`area`, clipped polygons) and their outline
/// (`outline`, the rings projected as lines) separately, so a cut at the
/// antimeridian, the horizon or the frame never appears as a stroked edge.
public struct SceneItem: Sendable {
    /// The item's geometry class.
    public enum Kind: String, Sendable { case area, line, point, decoration }
    public let kind: Kind
    /// Layer id, or `decoration:<name>`.
    public let layer: String
    public let feature: FeatureID?
    public let isFocus: Bool
    public let area: PlanarGeometry
    public let outline: PlanarGeometry
    public let points: [PlanarPoint]
    public let style: ResolvedStyle
}

/// The resolved planar scene in draw order (bottom first).
public struct MapScene: Sendable {
    public let frame: MapFrame
    public let items: [SceneItem]
    /// Labels drawn above every item, in placement order.
    public let labels: [PlacedLabel]
    /// The radius of the map's corners; what lies beyond them is not drawn.
    public var cornerRadius = 0.0

    /// A scene from items and placed labels.
    public init(frame: MapFrame, items: [SceneItem], labels: [PlacedLabel] = []) {
        self.frame = frame
        self.items = items
        self.labels = labels
    }
}

/// The projection actually used, with every parameter (declarations.md: record the choice).
public struct ResolvedProjection: Sendable, Equatable {
    public let kind: String
    public let rotation: [Double]
    public let scale: Double
    public let translate: [Double]
    public let clipAngle: Double?
    public let clipExtent: [Double]?
    public let chosenAutomatically: Bool
}

/// Per-layer outcome for the receipt.
public struct LayerReceipt: Sendable, Equatable {
    public let id: String
    public let source: String
    public let selected: Int
    public let drawn: Int
    public let clippedAway: Int
    public let omitted: Bool
    /// Features the layer filter rejected (not counted in `selected`).
    public let filteredOut: Int
    /// Features the filter could not decide (a field is missing); excluded, not counted in `selected`.
    public let filterUnknown: Int
}

/// The result of resolving a MapSpec against a bound catalog and inputs.
public struct ResolvedMap: Sendable {
    public let spec: MapSpec
    public let scene: MapScene
    public let projection: ResolvedProjection
    /// One projection per pane, left to right, for multi-pane maps (twin hemispheres); empty otherwise.
    public let panes: [ResolvedProjection]
    public let subjectFeatures: [FeatureID]
    public let layers: [LayerReceipt]
    public let catalogID: String?
    /// The label pass; nil when labels are off.
    public let labels: LabelReceipt?
    /// The data layer; nil without one.
    public let data: DataReceipt?
    public let diagnostics: [String]
}
