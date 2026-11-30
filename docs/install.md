# Installing Dodobian

Dodobian is Debian testing (Forky) with Dodo Desktop and the Dodobian package archive. You install
plain Debian with Debian's own installer, then turn it into Dodobian with one command.

> Dodobian follows Debian testing, and testing does not get security updates in a timely manner.

## 1. Debian

Take the weekly netinst image of Debian testing for amd64 and check it:

```sh
base=https://cdimage.debian.org/cdimage/weekly-builds/amd64/iso-cd
wget "$base/debian-testing-amd64-netinst.iso" "$base/SHA512SUMS" "$base/SHA512SUMS.sign"
# Debian Testing CDs Automatic Signing Key, as listed on https://www.debian.org/CD/verify
gpg --keyserver keyring.debian.org --recv-keys F41D30342F3546695F65C66942468F4009EA8AC3
gpg --verify SHA512SUMS.sign SHA512SUMS
sha512sum --ignore-missing -c SHA512SUMS
```

Install it as usual, with these choices:

- **Partitioning:** manual, as you like. Dodobian needs nothing special; snapshots before every
  `apt` (section 3) need `/` on Btrfs.
- **Root password:** leave it empty. Your user then gets `sudo`.
- **Software selection:** untick "Debian desktop environment" and every desktop below it; keep
  "standard system utilities".
- **Boot loader:** GRUB, on the EFI system partition of the disk you install to. Answer "no" to
  "Force GRUB installation to the EFI removable media path": that path may belong to another system.

## 2. Dodobian, one command

Log in on the text console as your user and run:

```sh
wget -O /tmp/dodobian-archive-keyring.deb https://apt.dodobian.org/pool/main/d/dodobian-archive-keyring/dodobian-archive-keyring_0.1.0_all.deb && echo "122ac350dcf4e0c4ec0a7ec9103af90845dc9b82eef6931776eabdc62b6bb4ff  /tmp/dodobian-archive-keyring.deb" | sha256sum -c && sudo apt install /tmp/dodobian-archive-keyring.deb && sudo apt update && sudo apt install dodobian-desktop
```

It downloads the package with the key of the Dodobian archive, refuses it unless its checksum is the
one above, installs it (the key, the APT source and a pin that keeps our builds ahead of Debian's),
then installs `dodobian-desktop`. Reboot: greetd asks for your name and password and starts Dodo.

`dodobian-desktop` brings Dodo Desktop, the login screen (greetd with tuigreet, set in
`/etc/greetd/dodobian.toml`), compressed swap in memory (zram, half of the RAM) and Dodobian's name
in `/etc/os-release`. GRUB keeps Debian's name, so the boot loader stays in `EFI/debian` and the
boot menu says Debian GNU/Linux. It never touches disks or swap partitions.

## 3. After the install

Each of these is optional.

**Snapshots before every `apt`** (`/` on Btrfs):

```sh
sudo apt install snapper
sudo snapper -c root create-config /
```

`snapper` then takes a pair of snapshots around every `apt` run.

**Firmware for AMD graphics.** The installer adds it when it sees the card; if it did not:

```sh
sudo apt install firmware-amd-graphics
```

**Hibernation** needs a swap partition at least as large as the RAM and Secure Boot off (the kernel
refuses hibernation under Secure Boot). zswap is turned off, as zram already compresses swap:

```sh
echo 'GRUB_CMDLINE_LINUX_DEFAULT="$GRUB_CMDLINE_LINUX_DEFAULT zswap.enabled=0"' | sudo tee /etc/default/grub.d/zswap.cfg
sudo update-grub
```

**Another system in the boot menu.** GRUB lists other systems only when asked to:

```sh
sudo apt install os-prober
echo 'GRUB_DISABLE_OS_PROBER=false' | sudo tee /etc/default/grub.d/os-prober.cfg
sudo update-grub
```

## Removing Dodobian

`sudo apt remove dodobian-desktop` gives `/etc/os-release` and dpkg's vendor back to Debian. To go
further:

```sh
sudo apt purge dodobian-desktop dodo-desktop greetd tuigreet systemd-zram-generator
sudo apt autoremove --purge
```

A few Debian packages come from our archive as rebuilds with our patches (their versions end in
`+dodobian<N>`: labwc, libxfce4windowing, xfce4-whiskermenu-plugin). Remove them, or put Debian's
versions back with `apt install <package>/forky`, **before** you remove `dodobian-archive-keyring`:
without the archive nothing updates them.
