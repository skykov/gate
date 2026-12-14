#ifndef GATE_NATIVE_H
#define GATE_NATIVE_H
#include <stddef.h>
#include <stdint.h>
#include <stdbool.h>
#ifdef __OBJC__
@class NWEndpoint;
typedef NWEndpoint *GateLegacyEndpoint;
#endif
typedef struct { uint8_t *data; size_t len; } GateBuffer;
typedef int32_t (*GatePlatformAction)(void *, const uint8_t *, size_t);
typedef int32_t (*GateCredentialCallback)(void *, const uint8_t *, size_t, uint8_t *, size_t, size_t *);
void *gate_macos_runtime_create(GatePlatformAction, void *);
void *gate_macos_runtime_create_with_broker(GatePlatformAction, GateCredentialCallback, void *);
int32_t gate_macos_runtime_command(void *, const uint8_t *, size_t, GateBuffer *);
int32_t gate_macos_runtime_snapshot(void *, GateBuffer *);
int32_t gate_macos_runtime_send_packet(void *, const uint8_t *, size_t);
int32_t gate_macos_runtime_send_session_packet(void *, const uint8_t *, size_t, const uint8_t *, size_t);
int32_t gate_macos_runtime_receive_packet(void *, GateBuffer *);
void gate_macos_buffer_free(GateBuffer);
void gate_macos_runtime_destroy(void *);
uint32_t gate_macos_protocol_version(void);
void *gate_macos_policy_new_json(const uint8_t *, size_t);
int32_t gate_macos_policy_route_host(void *, const uint8_t *, size_t);
int32_t gate_macos_policy_route_ip(void *, const uint8_t *, size_t);
int32_t gate_macos_policy_route_flow(void *, const uint8_t *, size_t, const uint8_t *, size_t);
void gate_macos_policy_free(void *);
/* The server verifies the audit token on every XPC message, never a PID. */
typedef char *(*GateControlHandler)(void *, const char *, const char *, const uint8_t *, size_t);
void *gate_native_xpc_listen(const char *, const char *, GateControlHandler, void *);
char *gate_native_xpc_call(const char *, const char *, const uint8_t *, size_t, uint32_t);
void *gate_native_xpc_open(const char *, const char *);
char *gate_native_xpc_request(void *, const uint8_t *, size_t, uint32_t);
void gate_native_xpc_close(void *);
void gate_native_xpc_set_callback(GateControlHandler, void *);
char *gate_native_xpc_callback(const uint8_t *, size_t, uint32_t);
char *gate_native_self_identity(void);
char *gate_native_audit_identity(const uint8_t *, size_t, const char *);
void gate_native_free(void *);
int32_t gate_native_bind_probe_socket(int32_t, uint32_t, char **);
#endif
