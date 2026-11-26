#!/usr/bin/env bash
# profil_os.sh - mengumpulkan profil arsitektur, sumber daya, dan keamanan SO Linux (bahan perbandingan POS).
# Pemakaian:  bash profil_os.sh | tee hasil/profil_linux.txt        (sebagian butuh sudo; yang gagal diberi tanda "-")
j() { printf '\n## %s\n' "$1"; }
c() { command -v "$1" >/dev/null 2>&1; }

echo "PROFIL SO LINUX - $(hostname) - $(date '+%F %T')"

j "A. Identitas dan arsitektur"
. /etc/os-release 2>/dev/null && echo "Distribusi : $PRETTY_NAME"
echo "Kernel     : $(uname -srm)"
echo "Jenis kernel: monolitik modular; modul termuat: $(lsmod 2>/dev/null | tail -n +2 | wc -l)"
echo "Init       : $(ps -p 1 -o comm= 2>/dev/null)"
echo "CPU        : $(grep -m1 'model name' /proc/cpuinfo | cut -d: -f2 | xargs) ; core: $(nproc)"

j "B. Sumber daya saat idle"
free -m
echo "Jumlah proses       : $(ps -e --no-headers | wc -l)"
echo "Layanan aktif (systemd): $(systemctl list-units --type=service --state=running --no-legend 2>/dev/null | wc -l)"
echo "Layanan terpasang aktif otomatis: $(systemctl list-unit-files --type=service --state=enabled --no-legend 2>/dev/null | wc -l)"
echo "Disk root           : $(df -h / | awk 'NR==2{print $3" terpakai dari "$2" ("$5")"}')"
echo "Paket terpasang     : $(dpkg -l 2>/dev/null | grep -c '^ii')"
c systemd-analyze && systemd-analyze time 2>/dev/null | head -2
echo "Tipe cgroup (cgroup2fs = v2): $(stat -fc %T /sys/fs/cgroup 2>/dev/null)"

j "C. 10 proses dengan memori terbesar"
ps -eo pid,user,rss,comm --sort=-rss 2>/dev/null | head -11

j "D. Keamanan: akses jaringan"
echo "Port mendengarkan (ss -tlnp):"; (ss -tlnp 2>/dev/null || sudo ss -tlnp 2>/dev/null) | head -12
echo "Firewall ufw:"; (sudo -n ufw status 2>/dev/null || ufw status 2>/dev/null || echo "-  (jalankan dengan sudo, atau ufw belum terpasang)") | head -4

j "E. Keamanan: kontrol akses dan isolasi"
echo "AppArmor:"; (sudo -n aa-status 2>/dev/null | head -3 || echo "-") 
echo "SELinux  : $(c getenforce && getenforce || echo 'tidak terpasang')"
echo "Pengguna login (UID>=1000): $(awk -F: '$3>=1000 && $3<65000{print $1}' /etc/passwd | tr '\n' ' ')"
echo "Anggota grup sudo   : $(getent group sudo | cut -d: -f4)"
echo "Pengguna layanan toko: $(id toko 2>/dev/null || echo '-')"
echo "Login root via SSH  : $(grep -hiE '^\s*PermitRootLogin' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/* 2>/dev/null | tail -1 || echo '-')"
echo "Login password SSH  : $(grep -hiE '^\s*PasswordAuthentication' /etc/ssh/sshd_config /etc/ssh/sshd_config.d/* 2>/dev/null | tail -1 || echo '-')"

j "F. Pembaruan keamanan"
echo "unattended-upgrades : $(dpkg -l unattended-upgrades 2>/dev/null | grep -q '^ii' && echo terpasang || echo 'tidak terpasang')"
echo "Paket dapat diperbarui: $(apt list --upgradable 2>/dev/null | tail -n +2 | wc -l)"
echo "Reboot diperlukan   : $([ -f /var/run/reboot-required ] && echo ya || echo tidak)"
