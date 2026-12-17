import 'package:abonman/core.dart';

import 'shared.dart';

class PolicyPage extends StatelessWidget {
  const PolicyPage({super.key, this.terms = false});
  final bool terms;

  static const _privacy = {
    'Hesap ve profil': 'Kullanıcı adın veya e-posta adresin ve şifrenle giriş yapabilirsin. Abonman adını, varsa kullanıcı adını ve e-posta adresini, profil fotoğrafının bağlantısını, forma numaranı, mevkilerini ve baskın ayağını saklar.',
    'Maç kayıtları': 'Kadro ve yedek sırası, katılım, iptal, takım eşleşmeleri, goller, asistler ve maç sonu oyları maçları düzenlemek ve istatistikleri hesaplamak için saklanır.',
    'Gruptan ayrılma': 'Ayrıldığında adın kadrodan kalkar. Geçmiş maçların grupta kalır. Yeniden katılırsan istatistiklerini geri yükleyebilmek için hesabınla eski üyeliğin arasındaki bağlantıyı saklarız. Hesabın veya grup silindiğinde bu bağlantı da silinir.',
    'Görünürlük ve oylama': 'Grup üyeleri oyuncu kartını, maç katılımını ve istatistiklerini görebilir. Profil fotoğrafının bağlantısına sahip herkes görseli açabilir. Maç sonunda verdiğin puanlar ve maçın oyuncusu tercihin diğer oyunculara adınla gösterilmez. Uygulama toplu sonuçları gösterir.',
    'Oturum ve paylaşım': 'Oturum bilgilerin bu cihazda tutulur. Veriler Supabase altyapısına şifreli bağlantıyla aktarılır. Abonman reklam göstermez ve kişisel verilerini satmaz veya pazarlama amacıyla paylaşmaz. Paylaşım menüsünden başka bir uygulamaya gönderdiğin içerikler o uygulamanın kurallarına tabidir.',
    'Bilgilerini güncelleme ve silme': 'Profil ekranından bilgilerini değiştirebilir, fotoğrafını kaldırabilir veya hesabını silebilirsin. Hesabını sildiğinde profilin, profil fotoğrafın ve kurucusu ve tek kayıtlı üyesi olduğun gruplar silinir. Diğer gruplarda maç geçmişin kimliğinden ayrılarak korunur. Kurucusu olduğun bir grupta başka kayıtlı üyeler varsa önce kuruculuğu devretmen gerekir.',
  };
  static const _terms = {
    'Hizmetin kapsamı': 'Abonman amatör halı saha maçlarını planlamak için kullanılan bir uygulamadır. Saha kiralama, ödemeler, sigorta ve saha güvenliği maçı düzenleyen grup ve katılımcıların sorumluluğundadır.',
    'Davet ve hesap güvenliği': 'Hesabını yalnızca kendi adına kullan. Davet bağlantılarını ve kodlarını izinsiz paylaşma.',
    'Katılım ve iptal': 'Asil kadroya veya yedek sırasına yalnızca katılmayı planladığın maçlarda yazıl. Gelemeyeceğin kesinleşirse yedeklere zaman kalması için kaydını hemen iptal et. Grup kurallarına göre geç iptaller istatistiklerine yansıyabilir.',
    'Adil kullanım': 'Oyuncuları maçtaki performanslarına göre değerlendir. Uygulamayı ticari amaçla, bahis veya kumar için kullanmak, botlarla kadro sırasını değiştirmek ve sistem güvenliğini zorlamak yasaktır.',
    'Grup yönetimi': 'Kurucular ve yöneticiler yetkileri kapsamında kayıtları kapatabilir, davet kodunu değiştirebilir ve kadro veya skor kayıtlarını düzeltebilir. Hizmet olduğu gibi sunulur. Kesintisiz çalışma garantisi verilmez ve şartlar gerektiğinde güncellenebilir.',
  };

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(terms ? 'Kullanım şartları' : 'Gizlilik politikası'),
    ),
    body: SafeArea(
      child: DetailWidth(
        child: ListView(
          padding: pagePadding,
          children: [
            if (terms) ...[
              const Text(
                'Abonman’a kaydolarak veya bir gruba katılarak aşağıdaki kuralları kabul edersin.',
              ),
              sectionGap,
            ],
            for (final entry in (terms ? _terms : _privacy).entries) ...[
              SectionTitle(entry.key),
              const SizedBox(height: 6),
              Text(
                entry.value,
                style: TextStyle(
                  color: context.c.secondary,
                  fontSize: 16,
                  height: 1.45,
                ),
              ),
              sectionGap,
            ],
          ],
        ),
      ),
    ),
  );
}
