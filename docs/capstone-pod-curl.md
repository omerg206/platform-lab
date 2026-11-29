# Capstone (week 7): what happens when a pod runs `curl https://api.example.com`

His words, step by step (dictated; Claude only fixes spelling and flags wrong facts).
Setup: a pod in EKS (VPC CNI, node in a private subnet), the outside server on the internet,
the subnet's 0.0.0.0/0 → NAT gateway → internet gateway.

## Steps

1. **Name first.** curl has only a name, so it must be resolved by DNS. The pod's `/etc/resolv.conf`
   has a `nameserver` line; in a cluster running NodeLocal DNSCache the first stop is NodeLocal, on the pod's
   own node. (The line is kube-dns's IP, on EKS usually 172.20.0.10; NodeLocal catches traffic to it on the node.)
2. **Search suffixes first.** `ndots:5`: the name has fewer than 5 dots, so the resolver first adds each
   search suffix (`api.example.com.default.svc.cluster.local`, `.svc.cluster.local`, `.cluster.local`),
   gets "no such name" for each, and only then asks for `api.example.com` itself.
3. **Who answers.** The `cluster.local` tries go NodeLocal → kube-dns (CoreDNS). The real name skips
   CoreDNS: NodeLocal forwards it straight to the VPC resolver (VPC base +2), which resolves it on the
   internet. (He said "kube-dns next"; the chart's default zone forwards to the node's upstream.)
4. **The SYN leaves the pod.** curl asks the pod's kernel for a TCP connection to the IP on port 443.
   The first packet is the SYN: from pod IP:random port, to server IP:443. It goes down the veth
   into the node.
5. **Swap 1 on the node.** No DNAT: it's not a Service IP, so kube-proxy's rules don't match. SNAT:
   pod IP → node IP, with a random port (the VPC CNI defaults: `EXTERNALSNAT=false`, `RANDOMIZESNAT=prng`).
   conntrack on the node records the swap so the reply can be sent back to the pod.
6. **Routing to the NAT gateway.** The node's subnet route table decides, not conntrack (his first guess):
   the private subnet's `0.0.0.0/0 → NAT gateway` line, the gateway sitting in a public subnet.
7. **Swap 2 at the NAT gateway.** It swaps the source again, node IP → its own private IP and a port it
   picks, and keeps its own table (with the port). Then the public subnet's route table,
   `0.0.0.0/0 → internet gateway`, sends it on.
8. **Swap 3 at the internet gateway.** One-to-one: the NAT gateway's private IP → its EIP; the port
   stays as the NAT gateway picked it (he first said "the gateway's IP + port"). The server sees the
   SYN from the EIP. (That is the address a vendor allowlists.)
9. **SYN-ACK back.** The server answers with a SYN-ACK to the EIP. Each place undoes its own swap, in
   reverse order (he said "NAT, gateway, node, cable"; the internet gateway comes first coming in):
   internet gateway EIP → NAT private IP; NAT gateway table → node IP:port; node conntrack →
   pod IP:port; down the veth into the pod. The pod sends the ACK; the TCP connection is open.
10. **TLS handshake.** His words: "SNI, then public key, and they send part of the session key to each
    other so both calculate the same". In order (TLS 1.3): ClientHello with the SNI (`api.example.com`)
    and curl's half of the key exchange; the server answers with its half, its certificate (public key)
    and a signature made with its private key; both combine the halves and each calculates the same
    session key, which never travels. ("Same signature" → same session key; the signature is the
    server's proof it owns the certificate.)
11. **Certificate checks, in curl.** His words: "the subject name field, and the key chain". The SAN must
    match `api.example.com`; the chain must run leaf → intermediate → a trusted root; the dates must be
    valid. In a pod the trusted roots come from the container image (`/etc/ssl/certs`), not the node,
    and a missing intermediate fails here (no browser-style fill-in).
12. **HTTP request and response.** His words: "packets with data, binary, they agreed on the details".
    On the wire it's encrypted with the session key, so nothing on the path can read it. Inside:
    `GET / HTTP/1.1` + `Host: api.example.com`. The response returns like the SYN-ACK (internet
    gateway → NAT gateway → node conntrack → veth), each place undoing its swap; curl decrypts it and
    prints the body.

3b. **DNS recursion (belongs after step 3).** His words: "root, then .com, then example.com". Root and
    .com don't give the IP (his first answer): each gives a referral, the NS records of the next level.
    Only example.com's own name server answers with the A record for `api.example.com`. On the way back
    the VPC resolver and NodeLocal cache it for its TTL.
