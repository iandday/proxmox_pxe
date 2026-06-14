# Automated Proxmox Installation over PXE



Download ISO and convert for PXE boot with answer file via HTTP
```bash
docker run --rm -v "$(pwd)":/data ubuntu:24.04 /bin/bash -c "
  apt-get update && apt-get install -y wget xorriso cpio zstd git genisoimage file squashfs-tools fdisk && \
  mkdir -p /tmp/iso /tmp/initrd-root /data/pixiecore && \
  
  # 1. Download official Proxmox ISO
  wget -q --show-progress https://enterprise.proxmox.com/iso/proxmox-ve_9.2-1.iso -O /tmp/proxmox-ve_9.2-1.iso && \

  # 2. Create the intermediate auto-install ISO
  echo 'deb [arch=amd64] http://download.proxmox.com/debian/pve trixie pve-no-subscription' > /etc/apt/sources.list.d/pve-install-repo.list && \
  wget https://enterprise.proxmox.com/debian/proxmox-release-trixie.gpg -O /etc/apt/trusted.gpg.d/proxmox-release-trixie.gpg && \
  apt-get update && apt-get install -y proxmox-auto-install-assistant && \
  proxmox-auto-install-assistant prepare-iso /tmp/proxmox-ve_9.2-1.iso \
    --fetch-from http \
    --url 'http://10.168.1.7:8080/answer.toml' \
    --output /tmp/proxmox-auto.iso && \

  # 3. Run the PXE converter script
  git clone https://github.com/morph027/pve-iso-2-pxe.git /tmp/converter && \
  cd /tmp/converter && \
  bash pve-iso-2-pxe.sh /tmp/proxmox-auto.iso && \

# 4. Move kernel and compress the raw initrd to gzip format
  cp /tmp/pxeboot/linux26 /data/pixiecore/vmlinuz && \
  gzip -c /tmp/pxeboot/initrd > /data/pixiecore/initrd.img
"
```

## Steps
PXE boot
install proxmox via answer file
run first boot script
  enable community repos
  update all packages
  create ansible user
  install python and ansible