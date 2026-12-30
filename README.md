# USB biçimlendirme ve okuma testi

Linux için Bash betiği. USB belleği mevcut verileriyle tarayabilir veya tek bir exFAT ya da FAT32 bölümü oluşturabilirsiniz.

## Fedora’da kurulum

Menü ve okuma testi için gerekli araçları kurun.

```bash
sudo dnf install bash coreutils util-linux e2fsprogs
```

Biçimlendirme için ek paketleri kurun.

```bash
sudo dnf install util-linux-core systemd-udev exfatprogs dosfstools
```

## Biçimlendirmeden test etme

Proje dizininde doğrudan test menüsünü açın.

```bash
sudo ./Cruzer-formatla.sh --test
```

1. USB’de açık dosyaları ve dosya yöneticisi pencerelerini kapatın.
2. Kapasite, model ve seri numarasını kontrol ederek USB numarasını girin.
3. Test menüsünde **1** ile taramayı başlatın veya **0** ile çıkın.

Betik bağlı bölümleri ayırır ve `badblocks` ile diskin tamamını salt okunur modda tarar. Bölüm tablosunu ve dosya sistemini yeniden oluşturmaz. İşlem sonunda bölümler otomatik olarak yeniden bağlanmaz.

Tarama ilk hatada durur. **Ctrl+C** ile iptal edebilirsiniz. Başarılı sonuç, tarama sırasında okuma hatası bulunmadığını gösterir. Yazma güvenilirliğini veya gerçek kapasiteyi doğrulamaz.

## Ana menü ve biçimlendirme

```bash
sudo ./Cruzer-formatla.sh
```

**1** aynı test menüsünü açar. **2** biçimlendirmeyi seçer. **0** betiği kapatır.

**Biçimlendirme seçilen USB’deki tüm bölümleri ve verileri siler.** Önce yedek alın.

1. USB belleği seçin. Dosya sistemi için **1** ile exFAT veya **2** ile FAT32 seçin.
2. Birden fazla etiket varsa korunacak adı seçin. Yalnızca etiket korunur.
3. İsteğe bağlı testi seçin. **Enter** testi atlar. **1** biçimlendirme sonrasında yeni bölümü okur. **2** yeni bölüme rastgele veri yazıp okur ve ardından dosya sistemini oluşturur. Yazma testini yarıda keserseniz bellek biçimlendirilmemiş kalabilir.
4. Hedefi tekrar kontrol edin. Silmeyi onaylamak için `SIL` veya `sil` yazın.

Betik MBR bölüm tablosu ve tek bölüm oluşturur, ardından dosya sistemini doğrular.

## USB listede görünmüyorsa

Her iki menü de yalnızca sistemin çıkarılabilir ve yazılabilir olarak tanıdığı USB diskleri listeler. Aygıtları `lsblk -o NAME,TRAN,RM,RO,SIZE,MODEL` ile kontrol edebilirsiniz. Betik güncel bir `lsblk` sürümü ve `DISK-SEQ` desteği gerektirir.
