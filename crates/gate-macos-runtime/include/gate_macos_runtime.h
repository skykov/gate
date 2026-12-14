#ifndef GATE_MACOS_RUNTIME_H
#define GATE_MACOS_RUNTIME_H
#include <stddef.h>
#include <stdint.h>
#ifdef __cplusplus
extern "C" {
#endif
typedef struct GateMacosRuntime GateMacosRuntime;
typedef struct GateMacosPolicy GateMacosPolicy;
typedef struct { uint8_t *data; size_t len; } GateMacosBuffer;
/* May run concurrently on Rust workers. Zero only after OS completion. */
typedef int32_t (*GateMacosPlatformCallback)(void *, const uint8_t *, size_t);
typedef int32_t (*GateMacosCredentialCallback)(void *, const uint8_t *, size_t, uint8_t *, size_t, size_t *);
uint32_t gate_macos_protocol_version(void);
GateMacosRuntime *gate_macos_runtime_create(GateMacosPlatformCallback, void *);
GateMacosRuntime *gate_macos_runtime_create_with_broker(GateMacosPlatformCallback, GateMacosCredentialCallback, void *);
int32_t gate_macos_runtime_command(GateMacosRuntime *, const uint8_t *, size_t, GateMacosBuffer *);
int32_t gate_macos_runtime_snapshot(GateMacosRuntime *, GateMacosBuffer *);
/* 0 queued, -2 backpressure, -3 not connected. */
int32_t gate_macos_runtime_send_packet(GateMacosRuntime *, const uint8_t *, size_t);
/* 1 packet, 0 empty, negative error. */
int32_t gate_macos_runtime_receive_packet(GateMacosRuntime *, GateMacosBuffer *);
void gate_macos_buffer_free(GateMacosBuffer);
/* Explicit Stop must complete first for intentional network restoration. */
void gate_macos_runtime_destroy(GateMacosRuntime *);
GateMacosPolicy *gate_macos_policy_new_json(const uint8_t *, size_t);
/* 0 PROXY, 1 DIRECT, 2 REJECT, -1 invalid (reject). */
int32_t gate_macos_policy_route_host(const GateMacosPolicy *, const uint8_t *, size_t);
int32_t gate_macos_policy_route_ip(const GateMacosPolicy *, const uint8_t *, size_t);
int32_t gate_macos_policy_route_flow(const GateMacosPolicy *, const uint8_t *, size_t, const uint8_t *, size_t);
void gate_macos_policy_free(GateMacosPolicy *);
#ifdef __cplusplus
}
#endif
#endif
