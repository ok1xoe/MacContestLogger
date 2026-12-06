import Foundation

/// What the display needs to know about a kind of spectrum source before it exists: its id, the name in the picker
/// and how to build one.
public struct SpectrumSourceDescriptor: Sendable {
    public let kind: SpectrumSourceKind
    /// The picker's label (a Czech translation key).
    public let title: String
    /// The lines carry frequencies on the band (an SDR, a scope, the demo band) rather than audio from the
    /// receiver: the display then marks the rig's dial frequency and shows the whole band the source covers.
    public let carriesBand: Bool
    /// Builds a self-contained source; `nil` for the kinds the model wires itself (the receiver audio needs the
    /// audio input, the external source the UDP listener, the Flex radio the network ports).
    public let make: (@Sendable () -> any SpectrumSource)?

    public init(kind: SpectrumSourceKind, title: String, carriesBand: Bool,
                make: (@Sendable () -> any SpectrumSource)? = nil) {
        self.kind = kind
        self.title = title
        self.carriesBand = carriesBand
        self.make = make
    }
}

/// The spectrum sources the display can show. A new source (a radio's scope, an SDR) is one more descriptor here;
/// the display, its options and the tuning, markers and spots work on whatever lines it delivers.
public struct SpectrumSourceRegistry: Sendable {

    public private(set) var descriptors: [SpectrumSourceDescriptor]

    public init(_ descriptors: [SpectrumSourceDescriptor] = []) {
        self.descriptors = descriptors
    }

    /// The sources MCL ships with.
    public static var standard: SpectrumSourceRegistry {
        SpectrumSourceRegistry([
            SpectrumSourceDescriptor(kind: .audio, title: "Audio přijímače", carriesBand: false),
            SpectrumSourceDescriptor(kind: .external, title: "Externí přes UDP (SDR, CW Skimmer…)", carriesBand: true),
            SpectrumSourceDescriptor(kind: .synthetic, title: "Ukázkové pásmo (bez rádia)", carriesBand: true,
                                     make: { SyntheticSpectrumSource() }),
            SpectrumSourceDescriptor(kind: .flex, title: "Flex SmartSDR (panadapter)", carriesBand: true),
            // Built by the model: it needs the serial port and the options of the CI-V link.
            SpectrumSourceDescriptor(kind: .icomScope, title: "Scope Icomu přes CI-V (vlastní sériový port)",
                                     carriesBand: true)
        ])
    }

    /// Adds a source, or replaces the one with the same kind.
    public mutating func register(_ descriptor: SpectrumSourceDescriptor) {
        if let index = descriptors.firstIndex(where: { $0.kind == descriptor.kind }) {
            descriptors[index] = descriptor
        } else {
            descriptors.append(descriptor)
        }
    }

    public func descriptor(for kind: SpectrumSourceKind) -> SpectrumSourceDescriptor? {
        descriptors.first { $0.kind == kind }
    }

    /// The kind to show for a stored one: itself when registered, otherwise the receiver audio (a source of a newer
    /// version, or one that was removed).
    public func resolve(_ kind: SpectrumSourceKind) -> SpectrumSourceKind {
        descriptor(for: kind) != nil ? kind : .audio
    }
}
