#!/usr/bin/env bash
set -Eeuo pipefail
export PATH=/usr/sbin:/usr/bin:/sbin:/bin
cd /
trap 'echo "İşlem durdu. Satır $LINENO, komut: $BASH_COMMAND" >&2' ERR
stop(){ echo "$*" >&2; exit 1; }
case "${1-}" in
  --test) mode=1 ;;
  '')
    printf '%s\n' '1) USB testi (biçimlendirmeden)' '2) USB biçimlendir (tüm veriler silinir)' '0) Çıkış'
    read -rp 'İşlem seçin: ' mode
    case $mode in
      0) exit 0 ;;
      1|2) ;;
      *) stop 'Geçersiz işlem.' ;;
    esac ;;
  *) stop 'Kullanım: sudo bash Cruzer-formatla.sh [--test]' ;;
esac
(( EUID == 0 )) || stop 'Proje dizininde sudo bash Cruzer-formatla.sh çalıştırın.'
required=(numfmt findmnt umount lsblk)
if [[ $mode == 2 ]]; then required+=(sfdisk udevadm blkid); fi
for cmd in "${required[@]}"; do
  command -v "$cmd" >/dev/null || stop "$cmd eksik. README.md içindeki kurulum adımlarına bakın."
done
columns=PATH,TYPE,TRAN,RM,RO,SIZE,LOG-SEC,DISK-SEQ,MODEL,SERIAL
devices=()
listing=$(lsblk -bdnro "$columns")
echo 'Yazılabilir, çıkarılabilir USB bellekler:'
while read -r path kind bus removable ro bytes sector seq details; do
  [[ $kind == disk && $bus == usb && $removable == 1 && $ro == 0 &&
     $bytes =~ ^[1-9][0-9]*$ && $seq =~ ^[0-9]+$ ]] || continue
  devices+=("$path $bytes $sector $seq")
  printf '%d) %s  %s  %s\n' "${#devices[@]}" "$path" "$(numfmt --to=iec-i --suffix=B "$bytes")" "${details//\\x20/ }"
done <<< "$listing"
(( ${#devices[@]} )) || stop 'Uygun USB bellek bulunamadı.'
read -rp 'USB numarasını girin (0 = iptal): ' index
[[ $index != 0 ]] || stop 'İptal edildi.'
[[ $index =~ ^[1-9][0-9]{0,5}$ ]] && (( index <= ${#devices[@]} )) || stop 'Geçersiz cihaz numarası.'
read -r d bytes sector seq <<< "${devices[index-1]}"
check_usb(){
  [[ -b $d && $(lsblk -bdnro PATH,TYPE,TRAN,RM,RO,SIZE,LOG-SEC,DISK-SEQ "$d") == "$d disk usb 1 0 $bytes $sector $seq" ]] ||
    stop 'Seçilen USB doğrulanamadı. Cihaz listesini yenilemek için betiği yeniden çalıştırın.'
  local tree
  tree=$(lsblk -nro TYPE,MOUNTPOINTS "$d")
  while read -r kind mount; do
    [[ $kind == disk || $kind == part ]] || stop 'USB başka bir aygıt tarafından kullanılıyor.'
    case $mount in
      ''|/run/media/*|/media/*|/mnt/*) ;;
      *) stop "USB kullanımda ($mount). İşlem durduruldu." ;;
    esac
  done <<< "$tree"
}
check_usb
lsblk -o NAME,SIZE,MODEL,SERIAL,FSTYPE,LABEL,MOUNTPOINTS "$d"
tmp=$(mktemp -d)
trap 'rm -f -- "$tmp/probe" "$tmp/errors"; rmdir -- "$tmp"' EXIT
idle(){
  check_usb
  mounts=$(lsblk -nr -o MOUNTPOINTS "$d")
  [[ -z ${mounts//[[:space:]]/} ]] || stop 'USB kullanımda. Dosya yöneticisindeki USB pencerelerini kapatın.'
}
unmount_usb(){
  local p
  check_usb
  for p in "$d"[0-9]* "$d"; do
    check_usb
    [[ -b $p ]] || continue
    if findmnt -rn -S "$p" >/dev/null; then umount "$p"; fi
  done
  idle
}
run_test(){
  local target=$1
  local -a options=()
  local status=0
  if [[ $test_mode == 2 ]]; then
    options=(-w -t random)
    echo 'Ctrl+C testi ve işlemi durdurur. USB biçimlendirilmemiş kalır.'
  else
    echo 'Ctrl+C okuma testini durdurur.'
  fi
  idle
  trap 'echo "Test iptal edildi." >&2; exit 130' INT
  badblocks -sv -b 4096 -e 1 -o "$tmp/errors" "${options[@]}" "$target" || status=$?
  trap - INT
  (( status == 0 )) && [[ -f $tmp/errors && ! -s $tmp/errors ]] || stop 'Bellek testi başarısız.'
  echo 'Bellek testi geçti.'
}
if [[ $mode == 1 ]]; then
  printf '%s\n' 'USB test menüsü' "1) $d diskinin tamamını salt okunur tara (bağlı bölümler ayrılır)" '0) Çıkış'
  read -rp 'Test seçin: ' test_mode
  case $test_mode in
    0) exit 0 ;;
    1) command -v badblocks >/dev/null || stop 'sudo dnf install e2fsprogs çalıştırın.' ;;
    *) stop 'Geçersiz test seçimi.' ;;
  esac
  unmount_usb
  run_test "$d"
  exit 0
fi
[[ $sector == 512 || $sector == 4096 ]] || stop 'Sektör boyutu desteklenmiyor.'
start=$((1048576 / sector))
(( bytes > 1048576 && bytes / sector <= 4294967296 )) || stop 'Disk boyutu MBR için uygun değil.'
read -rp 'Dosya sistemi seçin (1 = exFAT, 2 = FAT32): ' choice
case ${choice,,} in
  1|exfat) format=exFAT; part_type=7; package=exfatprogs; tools=(mkfs.exfat fsck.exfat) ;;
  2|fat32) format=FAT32; part_type=c; package=dosfstools; tools=(mkfs.fat fsck.fat) ;;
  *) stop 'Geçersiz seçim. İşlem iptal edildi.' ;;
esac
for cmd in "${tools[@]}"; do
  command -v "$cmd" >/dev/null || stop "$cmd eksik. Fedora’da sudo dnf install $package çalıştırın."
done
check_usb
labels=()
rows=$(lsblk -nrpo PATH,LABEL "$d")
while read -r device encoded; do
  [[ -n $encoded ]] || continue
  printf -v name '%b' "$encoded"
  [[ $name != *[[:cntrl:]]* ]] || stop 'Bölüm adı kontrol karakteri içeriyor.'
  labels+=("$name")
  printf '%d) %s  %s\n' "${#labels[@]}" "$device" "$name"
done <<< "$rows"
label=${labels[0]-}
if (( ${#labels[@]} > 1 )); then
  read -rp 'Korunacak bölüm adının numarası: ' n
  [[ $n =~ ^[1-9][0-9]{0,5}$ ]] && (( n <= ${#labels[@]} )) || stop 'Geçersiz seçim.'
  label=${labels[n-1]}
fi
make_fs(){
  local -a args=()
  case $format in
    exFAT)
      [[ -z $label ]] || args=(-L "$label")
      mkfs.exfat "${args[@]}" "$1" ;;
    FAT32)
      [[ -z $label ]] || args=(-n "$label")
      mkfs.fat -F 32 "${args[@]}" "$1" ;;
  esac
}
# Adın hedef dosya sisteminde aynen saklanabildiğini silmeden önce dene.
if [[ -n $label ]]; then
  truncate -s 128M "$tmp/probe"
  make_fs "$tmp/probe" >/dev/null &&
    [[ $(blkid -p -s LABEL -o value "$tmp/probe") == "$label" ]] ||
    stop "'$label' adı $format ile aynen korunamıyor. USB silinmedi."
fi
printf 'Korunacak ad: %s\n' "${label:-[adsız]}"
read -rp 'Bellek testi (Enter = atla, 1 = sadece okuma, 2 = yazma ve okuma (uzun sürer)): ' test_mode
case $test_mode in
  ''|0) test_mode=0 ;;
  1|2) command -v badblocks >/dev/null || stop 'sudo dnf install e2fsprogs çalıştırın.' ;;
  *) stop 'Geçersiz test seçimi.' ;;
esac
read -rp "$d üzerindeki TÜM bölümler ve veriler silinecek. Tek $format bölümü oluşturmak için SIL veya sil yazın: " answer
[[ $answer == SIL || $answer == sil ]] || stop 'İptal edildi.'
unmount_usb
printf 'label: dos\n\nstart=%s, type=%s\n' "$start" "$part_type" | sfdisk --wipe always --wipe-partitions always "$d"
udevadm settle
idle
p=${d}1
[[ $(lsblk -nrpo PATH "$d") == "$d"$'\n'"$p" ]] || stop 'Tek bölüm oluşturulduğu doğrulanamadı.'
[[ -b $p && $(lsblk -bnro SIZE "$p") == $((bytes-1048576)) ]] || stop 'Yeni bölüm boyutu doğrulanamadı.'
[[ $(lsblk -dnro PKNAME "$p") == "${d##*/}" ]] || stop 'Bölüm hedef diske ait değil.'
if [[ $test_mode == 2 ]]; then run_test "$p"; fi
idle
make_fs "$p"
sync
udevadm settle
idle
case $format in
  exFAT)
    fsck.exfat -n "$p"
    [[ $(blkid -p -s TYPE -o value "$p") == exfat ]] || stop 'exFAT doğrulanamadı.'
    ;;
  FAT32)
    fsck.fat -n "$p"
    [[ $(blkid -p -s TYPE -o value "$p") == vfat && $(blkid -p -s VERSION -o value "$p") == FAT32 ]] || stop 'FAT32 doğrulanamadı.'
    ;;
esac
if [[ -n $label ]]; then
  [[ $(blkid -p -s LABEL -o value "$p") == "$label" ]] || stop 'USB adı doğrulanamadı.'
fi
if [[ $test_mode == 1 ]]; then run_test "$p"; fi
echo "USB tek $format bölümü olarak hazır."
lsblk -o NAME,SIZE,FSTYPE,LABEL "$d"
