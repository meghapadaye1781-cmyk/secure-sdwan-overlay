import subprocess
import time

PRIMARY_GW = "172.31.1.1"
BACKUP_GW = "172.31.2.1"
TARGET_CORP_NET = "10.100.0.0/24"
LATENCY_LIMIT_MS = 50.0

def check_mpls_sla():
    cmd = ["sudo", "ip", "netns", "exec", "br1", "ping", "-c", "3", "-i", "0.2", "-W", "1", PRIMARY_GW]
    res = subprocess.run(cmd, capture_output=True, text=True)
    if res.returncode != 0:
        return 999.0, 100.0

    rtt = 999.0
    loss = 100.0
    for line in res.stdout.splitlines():
        if "packet loss" in line:
            loss = float(line.split("%")[0].split()[-1])
        if "rtt min/avg/max" in line:
            rtt = float(line.split("=")[1].split("/")[1])
    return rtt, loss

def steer_traffic(gateway, dev):
    subprocess.run(
        ["sudo", "ip", "netns", "exec", "br1", "ip", "route", "replace", TARGET_CORP_NET, "via", gateway, "dev", dev],
        check=True,
    )
    print(f"[POLICY ENFORCED] Corporate traffic steered via {gateway} ({dev})")

def main():
    active_path = "MPLS"
    print("=== SD-WAN Central SLA Policy Controller Started ===")
    while True:
        rtt, loss = check_mpls_sla()
        print(f"MPLS Tunnel Telemetry -> RTT: {rtt:.2f} ms | Loss: {loss:.1f}%")

        if (rtt > LATENCY_LIMIT_MS or loss > 0.0) and active_path == "MPLS":
            print("[ALERT] MPLS SLA Breached! Failing over to Broadband Overlay...")
            steer_traffic(BACKUP_GW, "wg_bb")
            active_path = "BROADBAND"
        elif rtt <= LATENCY_LIMIT_MS and loss == 0.0 and active_path == "BROADBAND":
            print("[RECOVERED] MPLS SLA Healthy! Restoring primary MPLS path...")
            steer_traffic(PRIMARY_GW, "wg_mpls")
            active_path = "MPLS"

        time.sleep(3)

if __name__ == "__main__":
    main()
