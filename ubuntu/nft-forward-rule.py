#!/usr/bin/env python3
"""
nft-forward-rule.py - manage vdock0 ACCEPT rules in the dockerd netns FORWARD chain.

Talks nftables netlink directly: no network, no apk, no iptables binary needed.
Runs inside a host-network container that shares dockerd's netns:

  docker run --rm --net=host --cap-add=NET_ADMIN \
      -v <this-dir>:/work:ro python:3.11-alpine python3 /work/nft-forward-rule.py

Modes:
  (default)  add the two vdock0 rules (idempotent - EEXIST = ok)
  --dump     print rules of FORWARD: handle + expr names (debug)
  --del      delete the vdock0 rules (re-test the write path)

All constants verified against include/uapi/linux/netfilter/{nf_tables,nfnetlink}.h:
  - enums carry an _UNSPEC=0 prefix (TABLE=1, CHAIN=2, HANDLE=3, EXPRESSIONS=4,
    POSITION=6, EXPR_NAME=1, EXPR_DATA=2, META_DREG=1, META_KEY=2,
    CMP_SREG/OP/DATA=1/2/3, DATA_VALUE=1, VERDICT_CODE=1)
  - NFT_META_IIFNAME=6, NFT_META_OIFNAME=7; NFT_REG_1=1
  - NFTA_RULE_POSITION is NLA_U64 = handle of the previous rule (0 = head)
  - NFNL_SUBSYS_NFTABLES=10; nlmsg_type = (subsys << 8) | msg
  - changes go in a batch: NFNL_MSG_BATCH_BEGIN(16) ... BATCH_END(17), one datagram
"""
import os
import socket
import struct
import sys

NETLINK_NETFILTER = 12
NFNL_SUBSYS_NFTABLES = 10
NFPROTO_IPV4 = 2
NFNL_MSG_BATCH_BEGIN = 16
NFNL_MSG_BATCH_END = 17

NFT_MSG_NEWRULE = 6
NFT_MSG_GETRULE = 7
NFT_MSG_DELRULE = 8

NLM_F_REQUEST = 0x001
NLM_F_MULTI = 0x002
NLM_F_ROOT = 0x100
NLM_F_ACK = 0x004
NLM_F_CREATE = 0x400
NLM_F_EXCL = 0x200
NLM_F_DUMP = NLM_F_ROOT | NLM_F_MULTI

NLMSG_ERROR = 2
NLMSG_DONE = 3

NFTA_RULE_TABLE = 1
NFTA_RULE_CHAIN = 2
NFTA_RULE_HANDLE = 3
NFTA_RULE_EXPRESSIONS = 4
NFTA_RULE_POSITION = 6
NFTA_LIST_ELEM = 1

NFTA_EXPR_NAME = 1
NFTA_EXPR_DATA = 2

NFTA_META_DREG = 1
NFTA_META_KEY = 2
NFT_META_IIFNAME = 6
NFT_META_OIFNAME = 7
NFT_REG_1 = 1

NFTA_CMP_SREG = 1
NFTA_CMP_OP = 2
NFTA_CMP_DATA = 3
NFT_CMP_EQ = 0

NFTA_DATA_VALUE = 1
NFTA_DATA_VERDICT = 2

NFTA_IMMEDIATE_DREG = 1
NFTA_IMMEDIATE_DATA = 2
NFT_REG_VERDICT = 0

NFTA_VERDICT_CODE = 1
NFT_ACCEPT = 1

NLA_F_NESTED = 0x8000
IFACE = "vdock0"
TABLE = "filter"
CHAIN = "FORWARD"


# ---------- message building ----------

def attr(t, payload):
    a = struct.pack("HH", len(payload) + 4, t) + payload
    return a + b"\x00" * ((-len(a)) % 4)


def u32(v):
    return struct.pack("!I", v)


def u64(v):
    return struct.pack("!Q", v)


def cstr(s):
    return s.encode() + b"\x00"


def expr(name, data_attrs):
    """flat [EXPR_NAME, EXPR_DATA] - LIST_ELEM wraps this directly;
    no extra nesting level (expr_parse parses LIST_ELEM's payload as the attr list)"""
    return attr(NFTA_EXPR_NAME, cstr(name)) + attr(NLA_F_NESTED | NFTA_EXPR_DATA, data_attrs)


def vdock0_rule_exprs(meta_key):
    load = expr("meta", attr(NFTA_META_DREG, u32(NFT_REG_1)) +
                attr(NFTA_META_KEY, u32(meta_key)))
    cmp_ = expr("cmp", attr(NFTA_CMP_SREG, u32(NFT_REG_1)) +
                attr(NFTA_CMP_OP, u32(NFT_CMP_EQ)) +
                attr(NLA_F_NESTED | NFTA_CMP_DATA,
                     attr(NFTA_DATA_VALUE, cstr(IFACE))))
    # the kernel has no "verdict" expr: verdicts are "immediate" into REG_VERDICT
    verdict = expr("immediate",
                   attr(NFTA_IMMEDIATE_DREG, u32(NFT_REG_VERDICT)) +
                   attr(NLA_F_NESTED | NFTA_IMMEDIATE_DATA,
                        attr(NLA_F_NESTED | NFTA_DATA_VERDICT,
                             attr(NFTA_VERDICT_CODE, u32(NFT_ACCEPT)))))
    return [load, cmp_, verdict]


def rule_payload(position, exprs=None, handle=None):
    """position: handle to insert before, or None = head of chain (no NLM_F_APPEND)."""
    out = attr(NFTA_RULE_TABLE, cstr(TABLE)) + attr(NFTA_RULE_CHAIN, cstr(CHAIN))
    if handle is not None:
        out += attr(NFTA_RULE_HANDLE, u64(handle))
    if exprs is not None:
        elems = b"".join(attr(NFTA_LIST_ELEM | NLA_F_NESTED, e) for e in exprs)
        out += attr(NLA_F_NESTED | NFTA_RULE_EXPRESSIONS, elems)
    if position is not None:
        out += attr(NFTA_RULE_POSITION, u64(position))
    return out


def nfmsg(msg_type, flags, seq, payload):
    nfgen = struct.pack("BBH", NFPROTO_IPV4, 0, 0)
    body = nfgen + payload
    return struct.pack("IHHII", 16 + len(body),
                       (NFNL_SUBSYS_NFTABLES << 8) | msg_type, flags, seq, 0) + body


def batch_msg(msg_type, seq):
    """BATCH_BEGIN / BATCH_END control message.
    The kernel reads the batch subsystem from BEGIN's nfgenmsg.res_id (BE16)."""
    nfgen = struct.pack("!BBH", 0, 0, NFNL_SUBSYS_NFTABLES)
    return struct.pack("IHHII", 16 + len(nfgen), msg_type, NLM_F_REQUEST, seq, 0) + nfgen


# ---------- netlink ----------

class Netlink:
    def __init__(self):
        self.s = socket.socket(socket.AF_NETLINK, socket.SOCK_RAW, NETLINK_NETFILTER)
        self.s.bind((0, 0))
        self.s.settimeout(10)
        self.seq = 0

    def next_seq(self):
        self.seq += 1
        return self.seq

    def send_batch(self, inner_msgs):
        """inner_msgs: list of raw nlmsgs; wrapped BEGIN/END, sent as one datagram"""
        parts = [batch_msg(NFNL_MSG_BATCH_BEGIN, self.next_seq())] + inner_msgs + \
                [batch_msg(NFNL_MSG_BATCH_END, self.next_seq())]
        self.s.sendall(b"".join(parts))

    def send(self, msg_type, flags, payload):
        sq = self.next_seq()
        self.send_batch([nfmsg(msg_type, flags, sq, payload)])
        return sq

    def send_raw(self, msg_type, flags, payload):
        """non-batched send - for NFNL_CB_RCU messages (GET*/DUMP)"""
        sq = self.next_seq()
        self.s.sendall(nfmsg(msg_type, flags, sq, payload))
        return sq

    def recv_until(self, sq, stop_on_done=False):
        """collect replies until ACK for sq (or DONE). Raises on nonzero error."""
        msgs = []
        while True:
            data = self.s.recv(1 << 20)
            off = 0
            done = False
            while off + 16 <= len(data):
                ln, typ, flags, rseq, pid = struct.unpack_from("IHHII", data, off)
                if ln < 16:
                    break
                body = data[off + 16:off + ln]
                if typ == NLMSG_ERROR:
                    err = struct.unpack_from("i", body, 0)[0]
                    if err != 0:
                        # body = [int error][copied original nlmsghdr+payload][extack attrs]
                        # NLMSGERR_ATTR_MSG (type 1) carries the kernel's complaint
                        msg = ""
                        if len(body) >= 20:
                            orig_len = struct.unpack_from("I", body, 4)[0]
                            off2 = 4 + ((orig_len + 3) & ~3)
                            while off2 + 4 <= len(body):
                                ln2, t2 = struct.unpack_from("HH", body, off2)
                                if ln2 < 4:
                                    break
                                if t2 == 1:
                                    msg = body[off2 + 4:off2 + ln2].rstrip(b"\x00").decode(errors="replace")
                                off2 += (ln2 + 3) & ~3
                        raise OSError(-err, os.strerror(-err) + (f" [{msg}]" if msg else ""))
                    done = True
                elif typ == NLMSG_DONE:
                    done = True
                    if stop_on_done:
                        return msgs
                else:
                    msgs.append((typ, body))
                off += (ln + 3) & ~3
            if done:
                return msgs


# ---------- helpers ----------

def walk_attrs(payload, depth=0, out=None):
    out = out if out is not None else []
    off = 0
    while off + 4 <= len(payload):
        ln, t = struct.unpack_from("HH", payload, off)
        if ln < 4 or off + ln > len(payload):
            break
        body = payload[off + 4:off + ln]
        out.append((depth, t, body))
        # kernel dumps often omit NLA_F_NESTED; also descend into known containers
        if t & NLA_F_NESTED or (t & 0x3fff) in (1, 2, 3, 4):
            walk_attrs(body, depth + 1, out)
        off += (ln + 3) & ~3
    return out


def dump_rules(nl):
    """return list of (handle, expr_names, raw) for FORWARD"""
    sq = nl.send_raw(NFT_MSG_GETRULE, NLM_F_REQUEST | NLM_F_DUMP,
                     attr(NFTA_RULE_TABLE, cstr(TABLE)) + attr(NFTA_RULE_CHAIN, cstr(CHAIN)))
    rules = []
    rule_type = (NFNL_SUBSYS_NFTABLES << 8) | NFT_MSG_NEWRULE
    for typ, body in nl.recv_until(sq, stop_on_done=True):
        if typ != rule_type:
            continue
        r = body[4:]  # strip nfgenmsg
        handle = None
        exprs = []
        for depth, t, b in walk_attrs(r):
            if depth == 0 and t == NFTA_RULE_HANDLE:
                handle = struct.unpack("!Q", b)[0]
            if t == NFTA_EXPR_NAME:
                s = b.rstrip(b"\x00")
                if all(32 <= c < 127 for c in s):  # skip binary payloads with type 1
                    exprs.append(s.decode())
        rules.append((handle, exprs, r))
    return rules


# ---------- modes ----------

def mode_add(nl):
    # NLM_F_EXCL does not dedup identical rules in the kernel, so plain
    # re-runs would pile up duplicates: delete existing vdock0 rules first.
    mode_del(nl)
    for key in (NFT_META_IIFNAME, NFT_META_OIFNAME):
        name = "iifname" if key == NFT_META_IIFNAME else "oifname"
        payload = rule_payload(None, vdock0_rule_exprs(key))  # position None = head
        nl.send(NFT_MSG_NEWRULE, NLM_F_REQUEST | NLM_F_ACK | NLM_F_CREATE | NLM_F_EXCL, payload)
        nl.recv_until(nl.seq)
        print(f"added: {name} == {IFACE} -> accept (FORWARD, head)")


def mode_del(nl):
    deleted = 0
    for handle, exprs, raw in dump_rules(nl):
        if handle is not None and IFACE.encode() in raw:
            nl.send(NFT_MSG_DELRULE, NLM_F_REQUEST | NLM_F_ACK,
                    rule_payload(None, handle=handle))
            nl.recv_until(nl.seq)
            deleted += 1
            print(f"deleted rule handle={handle}")
    if not deleted:
        print("no vdock0 rules found")


def mode_dump(nl):
    rules = dump_rules(nl)
    for i, (handle, exprs, raw) in enumerate(rules):
        print(f"rule#{i} handle={handle} exprs={exprs} len={len(raw)}")
    print(f"total: {len(rules)}")


def main():
    mode = sys.argv[1] if len(sys.argv) > 1 else "add"
    nl = Netlink()
    if mode == "--dump":
        mode_dump(nl)
    elif mode == "--del":
        mode_del(nl)
    else:
        mode_add(nl)


if __name__ == "__main__":
    main()