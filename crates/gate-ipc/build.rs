use std::path::PathBuf;

fn main() {
    let manifest = PathBuf::from(std::env::var_os("CARGO_MANIFEST_DIR").expect("manifest dir"));
    let proto_root = manifest.join("../../proto");
    let control = proto_root.join("gate/v1/control.proto");
    let agent = proto_root.join("gate/agent/v1/agent.proto");
    let protoc = protoc_bin_vendored::protoc_bin_path().expect("vendored protoc");

    // SAFETY: Cargo executes each build script in its own process. This changes
    // only the child environment used immediately by prost-build.
    unsafe {
        std::env::set_var("PROTOC", protoc);
    }

    let mut config = prost_build::Config::new();
    config.type_attribute(".", "#[derive(serde::Serialize, serde::Deserialize)]");
    // Clipboard credentials travel only in the authenticated protobuf reply.
    // Logging/diagnostic JSON and Debug must never expose their bytes.
    config.field_attribute(".gate.v1.SensitiveClipboardValue.utf8", "#[serde(skip)]");
    for field in [
        ".gate.v1.ProtonVpnRequest.sensitive_input",
        ".gate.v1.ProtonVpnResponse.sensitive_handoff",
    ] {
        config.field_attribute(field, "#[serde(skip)]");
    }
    config.skip_debug([
        ".gate.v1.SensitiveClipboardValue",
        ".gate.v1.ProtonVpnRequest",
        ".gate.v1.ProtonVpnResponse",
    ]);
    for message in ["RecoveryObservation", "RecoveryResourceObservation"] {
        config.type_attribute(format!(".gate.agent.v1.{message}"), "#[serde(default)]");
    }
    // Keep control envelopes small enough to pass cheaply across async queues.
    config.boxed(".gate.v1.ProfileList.shared_network_profile");
    config.boxed(".gate.v1.ControlRequest.payload.upsert_profile");
    config.boxed(".gate.v1.ControlRequest.payload.create_profile_with_identity");
    config.boxed(".gate.v1.ControlRequest.payload.reconfigure_active_profile");
    config.boxed(".gate.v1.ControlRequest.payload.save_network_settings");
    config.boxed(".gate.v1.ControlResponse.payload.network_settings");
    config.boxed(".gate.v1.EventEnvelope.payload.network_settings_changed");
    config.boxed(".gate.v1.ControlResponse.payload.status");
    config.boxed(".gate.v1.ControlResponse.payload.profile");
    config.boxed(".gate.v1.ControlResponse.payload.reconfigure");
    config.boxed(".gate.v1.ControlResponse.payload.connection_timeline");
    config.boxed(".gate.v1.ControlResponse.payload.network_quality");
    config.boxed(".gate.v1.ControlResponse.payload.vpn_gate_directory");
    config.boxed(".gate.v1.ControlRequest.payload.chain_profile");
    config.boxed(".gate.v1.EventEnvelope.payload.state_changed");
    config.boxed(".gate.v1.EventEnvelope.payload.exit_info_updated");
    config.boxed(".gate.v1.EventEnvelope.payload.network_quality_updated");
    config.boxed(".gate.v1.ConnectionSnapshot.network_quality");
    config.boxed(".gate.v1.NetworkQualityUpdated.snapshot");
    config.boxed(".gate.agent.v1.AgentState.plan");
    config.boxed(".gate.agent.v1.AgentState.replacement");
    config.boxed(".gate.agent.v1.TunnelReplacementStatus.target_plan");
    // The optional diagnostic extension must not inflate every Agent envelope.
    config.boxed(".gate.agent.v1.PlatformState.recovery_diagnostics");
    config.boxed(".gate.agent.v1.AgentError.linux_detail");
    config
        .compile_protos(&[control, agent], &[proto_root])
        .expect("compile protobuf contracts");
    println!("cargo:rerun-if-changed=../../proto/gate/v1/control.proto");
    println!("cargo:rerun-if-changed=../../proto/gate/agent/v1/agent.proto");
}
