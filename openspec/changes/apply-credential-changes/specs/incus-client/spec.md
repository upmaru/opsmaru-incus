# Spec Delta

## ADDED Requirements

### Requirement: Credential changes apply to new connections

Every new HTTPS connection SHALL use the content that the certificate, key and CA files have when it is opened, and the fingerprint of the connection it is opened for. This applies to buffered requests, transfers, raw channels, WebSockets and gateway relays, with and without a pool, and independently of file modification times. A connection MUST NOT resume a TLS session. The library MUST NOT open a connection when a file cannot be read, holds no usable certificate or not exactly one unencrypted private key, or when key and certificate do not match. It MUST NOT connect without the configured client certificate. Such a refusal SHALL be reported as the call's ordinary connection failure, without file paths or key material, and MUST NOT cause a retry. Connections that are already open keep the identity and trust they were opened with.

#### Scenario: Client certificate replaced

- **WHEN** the host replaces the certificate and key files, whether the new files have a newer or an older modification time
- **THEN** the next connection of every kind presents the new certificate

#### Scenario: CA replaced with a TLS 1.2 server

- **WHEN** a request to a TLS 1.2 server succeeded and the host then replaces the CA file with one that did not issue the server's certificate
- **THEN** the next connection is refused with `:connection` and no request is sent

#### Scenario: Fingerprint changed with a TLS 1.2 server

- **WHEN** a request to a TLS 1.2 server succeeded and the host then uses a connection with another fingerprint for the same address
- **THEN** the next connection is refused with `:connection` and no request is sent

#### Scenario: Rotation half done

- **WHEN** a call is made while the certificate and key do not match, or while one of the files is missing or incomplete
- **THEN** the call fails without opening a connection, and its error contains neither a path nor key material

#### Scenario: Channel open during a rotation

- **WHEN** the host replaces the files while a raw channel or WebSocket is open
- **THEN** that channel stays usable, and the next channel presents the new certificate

#### Scenario: Mutation after a rotation loses its response

- **WHEN** the server closes the connection of a mutation without a response after the files were replaced
- **THEN** the call reports `:uncertain` and the server received the request once
