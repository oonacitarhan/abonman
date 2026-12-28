// Single source for the legal and support copy. The in-app PolicyPage and the
// public pages in web/ (written by tool/legal_pages.dart) both read it, so the
// App Store privacy and support URLs always match what the app shows.
//
// Keep this file free of Flutter imports: the generator runs with plain Dart.

const supportEmail = 'abonman.app@gmail.com';
const webOrigin = 'https://abonman.vercel.app';
const policyUpdated = '18 Aralık 2026';

const privacyText = {
  'Hesap ve profil': 'Kullanıcı adın veya e-posta adresin ve şifrenle giriş yapabilirsin. Abonman adını, varsa kullanıcı adını ve e-posta adresini, profil fotoğrafının bağlantısını, forma numaranı, mevkilerini ve baskın ayağını saklar.',
  'Maç kayıtları': 'Kadro ve yedek sırası, katılım, iptal, takım eşleşmeleri, goller, asistler ve maç sonu oyları maçları düzenlemek ve istatistikleri hesaplamak için saklanır.',
  'Gruptan ayrılma': 'Ayrıldığında veya bir yönetici seni gruptan çıkardığında adın kadrodan kalkar. Geçmiş maçların grupta kalır. Yeniden katılırsan istatistiklerini geri yükleyebilmek için hesabınla eski üyeliğin arasındaki bağlantıyı saklarız. Hesabın veya grup silindiğinde bu bağlantı da silinir.',
  'Görünürlük ve oylama': 'Grup üyeleri oyuncu kartını, maç katılımını ve istatistiklerini görebilir. Profil fotoğrafının bağlantısına sahip herkes görseli açabilir. Maç sonunda verdiğin puanlar ve maçın oyuncusu tercihin diğer oyunculara adınla gösterilmez. Uygulama toplu sonuçları gösterir. Engellediğin oyuncuların listesi, ad ve fotoğraflarını sana gizlemek için hesabınla saklanır ve diğer oyunculara gösterilmez.',
  'Oturum ve paylaşım': 'Oturum bilgilerin bu cihazda tutulur. Veriler Supabase altyapısına şifreli bağlantıyla aktarılır. Abonman reklam göstermez ve kişisel verilerini satmaz veya pazarlama amacıyla paylaşmaz. Paylaşım menüsünden başka bir uygulamaya gönderdiğin içerikler o uygulamanın kurallarına tabidir.',
  'Hizmet sağlayıcılar': 'Hesap, maç ve fotoğraf verileri Supabase üzerinde, web uygulaması Vercel üzerinde barındırılır. Hava durumu tahmini için yalnızca sahanın konumu Open-Meteo’ya gönderilir; senin konumun kullanılmaz. Uygulamada reklam, analiz veya takip aracı yoktur.',
  'Bilgilerini güncelleme ve silme': 'Profil ekranından bilgilerini değiştirebilir, fotoğrafını kaldırabilir veya hesabını silebilirsin. Hesabını sildiğinde profilin, profil fotoğrafın ve kurucusu ve tek kayıtlı üyesi olduğun gruplar silinir. Diğer gruplarda maç geçmişin kimliğinden ayrılarak korunur. Kurucusu olduğun bir grupta başka kayıtlı üyeler varsa önce kuruculuğu devretmen gerekir.',
  'İletişim':
      'Gizlilikle ilgili soruların, verilerine erişme veya silme talepleri ve uygunsuz içerik bildirimleri için $supportEmail adresine yazabilirsin.',
};

const termsIntro =
    'Abonman’a kaydolarak veya bir gruba katılarak aşağıdaki kuralları kabul edersin.';

const termsText = {
  'Hizmetin kapsamı': 'Abonman amatör halı saha maçlarını planlamak için kullanılan bir uygulamadır. Saha kiralama, ödemeler, sigorta ve saha güvenliği maçı düzenleyen grup ve katılımcıların sorumluluğundadır.',
  'Davet ve hesap güvenliği': 'Hesabını yalnızca kendi adına kullan. Davet bağlantılarını ve kodlarını izinsiz paylaşma.',
  'Katılım ve iptal': 'Asil kadroya veya yedek sırasına yalnızca katılmayı planladığın maçlarda yazıl. Gelemeyeceğin kesinleşirse yedeklere zaman kalması için kaydını hemen iptal et. Grup kurallarına göre geç iptaller istatistiklerine yansıyabilir.',
  'Adil kullanım': 'Oyuncuları maçtaki performanslarına göre değerlendir. Uygulamayı ticari amaçla, bahis veya kumar için kullanmak, botlarla kadro sırasını değiştirmek ve sistem güvenliğini zorlamak yasaktır.',
  'Uygunsuz içerik':
      'Hakaret, taciz, nefret söylemi veya müstehcenlik içeren ad ve fotoğraflara izin verilmez. Böyle bir içerik görürsen oyuncu kartındaki menüden oyuncuyu bildir veya $supportEmail adresine yaz. Aynı menüden oyuncuyu engelleyebilirsin. Bildirimleri 24 saat içinde inceler, içeriği kaldırır ve gerekirse hesabı kapatırız. Grup yöneticileri kurallara uymayan oyuncuları gruptan çıkarabilir.',
  'Grup yönetimi': 'Kurucular ve yöneticiler yetkileri kapsamında kayıtları kapatabilir, davet kodunu değiştirebilir, oyuncuları gruptan çıkarabilir ve kadro veya skor kayıtlarını düzeltebilir. Hizmet olduğu gibi sunulur. Kesintisiz çalışma garantisi verilmez ve şartlar gerektiğinde güncellenebilir.',
};

const supportText = {
  'Bize ulaş':
      'Sorular, hata bildirimleri ve öneriler için $supportEmail adresine yaz. Genellikle iki iş günü içinde dönüş yaparız.',
  'Bir gruba katılmak': 'Abonman davetle çalışır. Organizatörden davet kodunu veya bağlantısını iste. Kayıttan sonra kodu girerek ya da Gruplarım ekranından istediğin zaman katılabilirsin.',
  'Şifreni unuttuysan':
      'E-posta adresiyle açılmış hesaplarda giriş ekranındaki Şifremi unuttum bağlantısı sıfırlama e-postası gönderir. Yalnızca kullanıcı adıyla açılmış hesaplar için $supportEmail adresine yaz.',
  'Hesabını silmek':
      'Uygulamada Profil ekranının altındaki Hesabımı sil düğmesine dokun ve şifrenle onayla. Aynı adım web uygulamasında da var. Kurucusu olduğun bir grupta başka üyeler varsa önce kuruculuğu devret. Uygulamaya giremiyorsan hesabının silinmesi için kayıtlı e-posta adresinden $supportEmail adresine yaz.',
  'Uygunsuz içerik bildirmek': 'Bir oyuncunun adı veya fotoğrafı uygunsuzsa oyuncu kartının sağ üstündeki menüden Oyuncuyu bildir seçeneğine dokun. Bildirimleri 24 saat içinde inceleriz. Grup yöneticileri oyuncuyu gruptan da çıkarabilir.',
  'Bir oyuncuyu engellemek': 'Aynı menüdeki Oyuncuyu engelle seçeneği oyuncunun adını ve fotoğrafını sana gizler. Kadro, takımlar ve istatistikler değişmez, engellediğin oyuncuya bildirilmez. Engeli Profil ekranındaki Engellenen oyuncular bölümünden kaldırabilirsin.',
};
