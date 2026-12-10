# DisplayLink DL-6950 (Cudy CS700) bring-up — status

Goal: drive the Cudy DisplayLink dock's monitor from Montr without DisplayLink Manager.

## Where we are

The native USB transport (`DisplayLinkUSBTransportBridge.m`) currently reaches, in order:

1. USB video interface open + bulk pipe map (`0x02/0x84/0x08/0x0a/0x0b/0x0c`) ✓
2. DL3 plaintext init — dock ACKs ✓
3. Full HDCP 2.2: AKE (cert, RSA-OAEP No_Stored_km), H′/L′ verify, LC, SKE, repeater V,
   Stream_Manage → **`Stream_Ready` (msg 0x11) received** ✓
4. Stream-open arm marker + encrypted `msg0` sent → **dock returns 0 `sub=0x45` replies** ✗

Step 4 is the wall: no CP engagement → no EP08 pixels → monitor stays dark.

## What is PROVEN (offline, no dock needed)

**Our CP crypto and `msg0` framing are byte-exact to DisplayLink Manager's real captured
wire.** `+[DisplayLinkUSBTransportBridge runControlPlaneCryptoSelfTest]` runs three KATs:

- AES-128-ECB (FIPS-197) and AES-CMAC (RFC 4493) — the primitives.
- The full `msg0` frame builder vs DLM's cold-ref capture (`ks/riv/content` → captured wire,
  vino `captures/cold-ref-20260608-200850`, t=36.813765). Reproduces the 64-byte frame
  byte-for-byte, including the per-id `aux` header field (id=0x14 → 0x0a, **not** body/4).

The self-test runs on `startMonitoring()` and shows in Advanced → Debug. If it ever reports
anything but ALL PASS, the crypto path regressed — that is the first thing to check.

Implication: the `sub=0x45=0` wall is **not** our crypto or framing. This matches the
conclusion of the most advanced public effort (vino / FireBurn), which made cold-plug traffic
byte-identical to DLM and still got 0 engagement acks — see their `docs/BLOCKER.md`.

## What changed most recently (handshake push)

- `wait_cap_complete` ordering: before arming the stream-open marker, drain EP84 until the
  dock's terminal capability block (inner `id=0x0b`) and then until quiet. vino documents that
  arming early (before the dock finishes its post-Stream_Manage cap burst / `RepeaterAuth_
  Stream_Ready`) is what makes the dock NAK `msg0` ~100 ms and dump a 16 KB error block.
- Hardware-verified on the Cudy CS700 / DL-6950, 2026-06-26: Montr can now claim interface 0
  directly with DisplayLink Manager closed, reaches `Stream_Ready`, and still receives 0
  encrypted `sub=0x45` replies after the stream-open marker + `msg0`.
- The signed-app diagnostic now keeps a pending EP84 frame queue, records early ACKs instead of
  dropping them from diagnostics, and tests the default async path, async reader + sync writer,
  sync retry, an EP02 clear-halt/data-toggle experiment before the arm step, a diagnostic-only
  sealed heartbeat after `msg0`, and explicit HDCP ACK pacing after each outbound HDCP frame.
  On this Cudy all six default-payload scenarios reproduce
  `frames=17 encryptedReplies=0 streamReady=yes capAcks=7`.
- Stream_Manage payload variants, 2026-06-26:
  - `default` and `zero-last`: all six scenarios reach `Stream_Ready`; encrypted replies stay 0.
  - `single-type0` and `single-type1`: all six scenarios lose `Stream_Ready`, so the replicated
    default stream description remains the least-bad path.
- Montr now closes DisplayLink Manager automatically when a DisplayLink adapter is present, so
  the reference driver does not hold the USB interface while the native transport is trying to
  bring the dock up.

## Open, genuinely untested host-side levers (need the dock)

1. **Re-baseline DLM** on the exact dock+monitor — confirm DisplayLink Manager itself still
   engages. If it also fails, the wall is environmental, not ours.
2. **Downstream topology / stream type** — cold plug with no monitor, a non-HDCP sink, and
   `STREAMID_TYPE = 0x00` (Type 0) instead of replicated Type 1.
3. **pace_cap_ack** — read the per-frame `id=0x14 sub=0x10` ack after every cap/AKE OUT before
   the next OUT (no back-to-back ctr6→ctr7). Partially present; verify against a fresh capture.
4. **Capture DLM's cold-plug bring-up on THIS dock and diff** against Montr's wire. This is the
   single most useful instrument — turns guessing into a guided diff.

vino's verdict after exhausting host-side options: a **dock-firmware gate** keyed on internal
state not reachable from the host wire (the `.spkg` firmware is decrypted by a fused in-dock
key). If a paired hardware-analyzer trace shows Montr and DLM are physically identical and the
dock still refuses, there is no host-reachable lever left.

References: vino-docs `BLOCKER.md`, `CONTROL-PLANE.md`, `CP-HANDSHAKE.md`; vino-patches
`vino/v2-0003` (CP seal + `aux_for_id`), `v2-0002` (crypto self-test vectors).
