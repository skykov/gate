// Fixed update error messages; never interpolate backend diagnostics.
const kUpdateCheckCatalogs = <String, Map<String, String>>{
  'en': {
    'update_check_failed':
        "Update check failed. Try again; if it persists, download the latest version from the official release page.",
    'update_check_network':
        "Could not reach the update server, or the request timed out. Check your network and try again.",
    'update_check_rate_limited':
        "The update server has temporarily limited update requests. Please try again later.",
    'update_check_unavailable':
        "Update information is unavailable. Try again later or open the official release page.",
    'update_check_response_too_large':
        "The update response exceeded the safety size limit. Check the official release page for a newer version.",
    'update_check_invalid_response':
        "The update server returned invalid update information. The update check was stopped. Try again later or open the official release page.",
  },
  'zh_CN': {
    'update_check_failed': "检查更新失败。请重试；若仍失败，请前往官方发布页下载最新版本。",
    'update_check_network': "无法连接更新服务器，或请求已超时。请检查网络后重试。",
    'update_check_rate_limited': "更新服务器暂时限制了更新请求，请稍后重试。",
    'update_check_unavailable': "暂时无法获取更新信息，请稍后重试或打开官方发布页。",
    'update_check_response_too_large': "更新响应超过安全大小限制。请前往官方发布页查看新版本。",
    'update_check_invalid_response': "更新服务器返回的更新信息无效，已停止检查。请稍后重试或打开官方发布页。",
  },
  'zh_TW': {
    'update_check_failed': "檢查更新失敗。請重試；若仍失敗，請前往官方發佈頁下載最新版本。",
    'update_check_network': "無法連線至更新伺服器，或請求已逾時。請檢查網路後重試。",
    'update_check_rate_limited': "更新伺服器暫時限制了更新請求，請稍後重試。",
    'update_check_unavailable': "暫時無法取得更新資訊，請稍後重試或開啟官方發佈頁。",
    'update_check_response_too_large': "更新回應超過安全大小限制。請前往官方發佈頁查看新版本。",
    'update_check_invalid_response': "更新伺服器傳回的更新資訊無效，已停止檢查。請稍後重試或開啟官方發佈頁。",
  },
  'zh_HK': {
    'update_check_failed': "檢查更新失敗。請重試；若仍失敗，請前往官方發佈頁下載最新版本。",
    'update_check_network': "無法連線至更新伺服器，或請求已逾時。請檢查網絡後重試。",
    'update_check_rate_limited': "更新伺服器暫時限制了更新請求，請稍後重試。",
    'update_check_unavailable': "暫時無法取得更新資訊，請稍後重試或開啟官方發佈頁。",
    'update_check_response_too_large': "更新回應超過安全大小限制。請前往官方發佈頁查看新版本。",
    'update_check_invalid_response': "更新伺服器傳回的更新資訊無效，已停止檢查。請稍後重試或開啟官方發佈頁。",
  },
  'ja': {
    'update_check_failed':
        "更新の確認に失敗しました。再試行してください。解消しない場合は、公式リリースページから最新版をダウンロードしてください。",
    'update_check_network':
        "更新サーバーに接続できないか、リクエストがタイムアウトしました。ネットワークを確認してから再試行してください。",
    'update_check_rate_limited':
        "更新サーバーが更新リクエストを一時的に制限しています。しばらくしてから再試行してください。",
    'update_check_unavailable':
        "更新情報を取得できません。しばらくしてから再試行するか、公式リリースページを開いてください。",
    'update_check_response_too_large':
        "更新応答が安全上のサイズ制限を超えました。公式リリースページで新しいバージョンを確認してください。",
    'update_check_invalid_response':
        "更新サーバーから返された更新情報が無効でした。確認を停止しました。しばらくしてから再試行するか、公式リリースページを開いてください。",
  },
  'ko': {
    'update_check_failed':
        "업데이트 확인에 실패했습니다. 다시 시도하고, 계속 실패하면 공식 릴리스 페이지에서 최신 버전을 다운로드하세요.",
    'update_check_network':
        "업데이트 서버에 연결할 수 없거나 요청 시간이 초과되었습니다. 네트워크를 확인한 뒤 다시 시도하세요.",
    'update_check_rate_limited':
        "업데이트 서버가 업데이트 요청을 일시적으로 제한하고 있습니다. 잠시 후 다시 시도하세요.",
    'update_check_unavailable':
        "업데이트 정보를 사용할 수 없습니다. 잠시 후 다시 시도하거나 공식 릴리스 페이지를 여세요.",
    'update_check_response_too_large':
        "업데이트 응답이 안전 크기 제한을 초과했습니다. 공식 릴리스 페이지에서 새 버전을 확인하세요.",
    'update_check_invalid_response':
        "업데이트 서버가 잘못된 업데이트 정보를 반환했습니다. 업데이트 확인을 중지했습니다. 잠시 후 다시 시도하거나 공식 릴리스 페이지를 여세요.",
  },
  'es': {
    'update_check_failed':
        "No se pudo comprobar si hay actualizaciones. Inténtalo de nuevo; si el problema persiste, descarga la última versión desde la página oficial de versiones.",
    'update_check_network':
        "No se pudo conectar con el servidor de actualizaciones o la solicitud agotó el tiempo de espera. Comprueba tu red y vuelve a intentarlo.",
    'update_check_rate_limited':
        "El servidor de actualizaciones ha limitado temporalmente las solicitudes. Inténtalo de nuevo más tarde.",
    'update_check_unavailable':
        "La información de actualizaciones no está disponible. Inténtalo más tarde o abre la página oficial de versiones.",
    'update_check_response_too_large':
        "La respuesta de actualización superó el límite de tamaño de seguridad. Busca una versión más reciente en la página oficial de versiones.",
    'update_check_invalid_response':
        "El servidor de actualizaciones devolvió información no válida. Se detuvo la comprobación. Inténtalo más tarde o abre la página oficial de versiones.",
  },
  'pt': {
    'update_check_failed':
        "Falha ao verificar atualizações. Tente novamente; se persistir, baixe a versão mais recente na página oficial de versões.",
    'update_check_network':
        "Não foi possível conectar ao servidor de atualizações ou a solicitação expirou. Verifique sua rede e tente novamente.",
    'update_check_rate_limited':
        "O servidor de atualizações limitou temporariamente as solicitações. Tente novamente mais tarde.",
    'update_check_unavailable':
        "As informações de atualização não estão disponíveis. Tente novamente mais tarde ou abra a página oficial de versões.",
    'update_check_response_too_large':
        "A resposta de atualização excedeu o limite de tamanho de segurança. Verifique a página oficial de versões para uma versão mais recente.",
    'update_check_invalid_response':
        "O servidor de atualizações retornou informações inválidas. A verificação foi interrompida. Tente novamente mais tarde ou abra a página oficial de versões.",
  },
  'fr': {
    'update_check_failed':
        "Échec de la recherche de mise à jour. Réessayez ; si le problème persiste, téléchargez la dernière version depuis la page officielle des versions.",
    'update_check_network':
        "Impossible de joindre le serveur de mise à jour ou la requête a expiré. Vérifiez votre réseau et réessayez.",
    'update_check_rate_limited':
        "Le serveur de mise à jour a temporairement limité les demandes. Réessayez plus tard.",
    'update_check_unavailable':
        "Les informations de mise à jour sont indisponibles. Réessayez plus tard ou ouvrez la page officielle des versions.",
    'update_check_response_too_large':
        "La réponse de mise à jour dépasse la limite de taille de sécurité. Consultez la page officielle des versions pour une version plus récente.",
    'update_check_invalid_response':
        "Le serveur de mise à jour a renvoyé des informations invalides. La vérification a été arrêtée. Réessayez plus tard ou ouvrez la page officielle des versions.",
  },
  'nl': {
    'update_check_failed':
        "Bijwerken controleren mislukt. Probeer het opnieuw; als het probleem aanhoudt, download dan de nieuwste versie van de officiële releasepagina.",
    'update_check_network':
        "Kan de updateserver niet bereiken of de aanvraag is verlopen. Controleer je netwerk en probeer het opnieuw.",
    'update_check_rate_limited':
        "De updateserver heeft updateverzoeken tijdelijk beperkt. Probeer het later opnieuw.",
    'update_check_unavailable':
        "Update-informatie is niet beschikbaar. Probeer het later opnieuw of open de officiële releasepagina.",
    'update_check_response_too_large':
        "Het update-antwoord overschreed de veiligheidslimiet voor grootte. Bekijk de officiële releasepagina voor een nieuwere versie.",
    'update_check_invalid_response':
        "De updateserver gaf ongeldige update-informatie terug. De controle is gestopt. Probeer het later opnieuw of open de officiële releasepagina.",
  },
  'ru': {
    'update_check_failed':
        "Не удалось проверить обновления. Повторите попытку; если ошибка сохраняется, скачайте последнюю версию со страницы официальных выпусков.",
    'update_check_network':
        "Не удалось подключиться к серверу обновлений или истекло время ожидания. Проверьте сеть и повторите попытку.",
    'update_check_rate_limited':
        "Сервер обновлений временно ограничил запросы. Повторите попытку позже.",
    'update_check_unavailable':
        "Информация об обновлениях недоступна. Повторите попытку позже или откройте страницу официальных выпусков.",
    'update_check_response_too_large':
        "Ответ обновления превысил допустимый размер. Проверьте страницу официальных выпусков на наличие новой версии.",
    'update_check_invalid_response':
        "Сервер обновлений вернул недействительные данные. Проверка остановлена. Повторите попытку позже или откройте страницу официальных выпусков.",
  },
  'tr': {
    'update_check_failed':
        "Güncelleme denetimi başarısız. Yeniden deneyin; sorun sürerse en son sürümü resmi sürüm sayfasından indirin.",
    'update_check_network':
        "Güncelleme sunucusuna ulaşılamadı veya istek zaman aşımına uğradı. Ağınızı kontrol edip yeniden deneyin.",
    'update_check_rate_limited':
        "Güncelleme sunucusu istekleri geçici olarak sınırladı. Lütfen daha sonra yeniden deneyin.",
    'update_check_unavailable':
        "Güncelleme bilgileri kullanılamıyor. Daha sonra yeniden deneyin veya resmi sürüm sayfasını açın.",
    'update_check_response_too_large':
        "Güncelleme yanıtı güvenli boyut sınırını aştı. Yeni bir sürüm için resmi sürüm sayfasına bakın.",
    'update_check_invalid_response':
        "Güncelleme sunucusu geçersiz bilgi döndürdü. Denetim durduruldu. Daha sonra yeniden deneyin veya resmi sürüm sayfasını açın.",
  },
  'fa': {
    'update_check_failed':
        "بررسی به‌روزرسانی ناموفق بود. دوباره تلاش کنید؛ اگر ادامه داشت، آخرین نسخه را از صفحه رسمی انتشار دریافت کنید.",
    'update_check_network':
        "اتصال به سرور به‌روزرسانی برقرار نشد یا درخواست منقضی شد. شبکه خود را بررسی کنید و دوباره تلاش کنید.",
    'update_check_rate_limited':
        "سرور به‌روزرسانی درخواست‌ها را موقتاً محدود کرده است. لطفاً بعداً دوباره تلاش کنید.",
    'update_check_unavailable':
        "اطلاعات به‌روزرسانی در دسترس نیست. بعداً دوباره تلاش کنید یا صفحه رسمی انتشار را باز کنید.",
    'update_check_response_too_large':
        "پاسخ به‌روزرسانی از محدودیت اندازه امنیتی فراتر رفت. برای نسخه جدیدتر صفحه رسمی انتشار را ببینید.",
    'update_check_invalid_response':
        "سرور به‌روزرسانی اطلاعات نامعتبری برگرداند. بررسی متوقف شد. بعداً دوباره تلاش کنید یا صفحه رسمی انتشار را باز کنید.",
  },
  'ar': {
    'update_check_failed':
        "فشل التحقق من التحديثات. حاول مرة أخرى؛ إذا استمرت المشكلة، فقم بتنزيل أحدث إصدار من صفحة الإصدارات الرسمية.",
    'update_check_network':
        "تعذر الوصول إلى خادم التحديثات أو انتهت مهلة الطلب. تحقق من شبكتك وحاول مرة أخرى.",
    'update_check_rate_limited':
        "قيّد خادم التحديثات الطلبات مؤقتًا. يرجى المحاولة مرة أخرى لاحقًا.",
    'update_check_unavailable':
        "معلومات التحديث غير متاحة. حاول مرة أخرى لاحقًا أو افتح صفحة الإصدارات الرسمية.",
    'update_check_response_too_large':
        "تجاوز رد التحديث الحد الآمن للحجم. راجع صفحة الإصدارات الرسمية للحصول على إصدار أحدث.",
    'update_check_invalid_response':
        "أعاد خادم التحديثات معلومات غير صالحة. تم إيقاف التحقق. حاول مرة أخرى لاحقًا أو افتح صفحة الإصدارات الرسمية.",
  },
  'de': {
    'update_check_failed':
        "Update-Prüfung fehlgeschlagen. Erneut versuchen; falls es weiterhin fehlschlägt, die neueste Version von der offiziellen Release-Seite herunterladen.",
    'update_check_network':
        "Der Update-Server war nicht erreichbar oder die Anfrage hat das Zeitlimit überschritten. Netzwerk prüfen und erneut versuchen.",
    'update_check_rate_limited':
        "Der Update-Server hat Update-Anfragen vorübergehend begrenzt. Bitte später erneut versuchen.",
    'update_check_unavailable':
        "Update-Informationen sind nicht verfügbar. Später erneut versuchen oder die offizielle Release-Seite öffnen.",
    'update_check_response_too_large':
        "Die Update-Antwort hat das Sicherheitsgrößenlimit überschritten. Auf der offiziellen Release-Seite nach einer neueren Version suchen.",
    'update_check_invalid_response':
        "Der Update-Server hat ungültige Update-Informationen zurückgegeben. Die Prüfung wurde beendet. Später erneut versuchen oder die offizielle Release-Seite öffnen.",
  },
  'id': {
    'update_check_failed':
        "Pemeriksaan pembaruan gagal. Coba lagi; jika masih gagal, unduh versi terbaru dari halaman rilis resmi.",
    'update_check_network':
        "Tidak dapat terhubung ke server pembaruan, atau permintaan habis waktu. Periksa jaringan Anda dan coba lagi.",
    'update_check_rate_limited':
        "Server pembaruan sementara membatasi permintaan pembaruan. Coba lagi nanti.",
    'update_check_unavailable':
        "Informasi pembaruan tidak tersedia. Coba lagi nanti atau buka halaman rilis resmi.",
    'update_check_response_too_large':
        "Respons pembaruan melebihi batas ukuran keamanan. Lihat halaman rilis resmi untuk versi yang lebih baru.",
    'update_check_invalid_response':
        "Server pembaruan mengembalikan informasi pembaruan yang tidak valid. Pemeriksaan dihentikan. Coba lagi nanti atau buka halaman rilis resmi.",
  },
  'it': {
    'update_check_failed':
        "Controllo aggiornamenti non riuscito. Riprova; se il problema persiste, scarica l'ultima versione dalla pagina ufficiale delle versioni.",
    'update_check_network':
        "Impossibile raggiungere il server degli aggiornamenti o richiesta scaduta. Controlla la rete e riprova.",
    'update_check_rate_limited':
        "Il server degli aggiornamenti ha limitato temporaneamente le richieste. Riprova più tardi.",
    'update_check_unavailable':
        "Le informazioni sugli aggiornamenti non sono disponibili. Riprova più tardi o apri la pagina ufficiale delle versioni.",
    'update_check_response_too_large':
        "La risposta dell'aggiornamento ha superato il limite di sicurezza. Controlla la pagina ufficiale delle versioni per una versione più recente.",
    'update_check_invalid_response':
        "Il server degli aggiornamenti ha restituito informazioni non valide. Controllo interrotto. Riprova più tardi o apri la pagina ufficiale delle versioni.",
  },
  'pl': {
    'update_check_failed':
        "Sprawdzanie aktualizacji nie powiodło się. Spróbuj ponownie; jeśli problem nadal występuje, pobierz najnowszą wersję z oficjalnej strony wydań.",
    'update_check_network':
        "Nie można połączyć się z serwerem aktualizacji lub upłynął limit czasu żądania. Sprawdź połączenie sieciowe i spróbuj ponownie.",
    'update_check_rate_limited':
        "Serwer aktualizacji tymczasowo ograniczył żądania. Spróbuj ponownie później.",
    'update_check_unavailable':
        "Informacje o aktualizacjach są niedostępne. Spróbuj ponownie później lub otwórz oficjalną stronę wydań.",
    'update_check_response_too_large':
        "Odpowiedź aktualizacji przekroczyła limit bezpieczeństwa rozmiaru. Sprawdź nowszą wersję na oficjalnej stronie wydań.",
    'update_check_invalid_response':
        "Serwer aktualizacji zwrócił nieprawidłowe informacje. Sprawdzanie zostało zatrzymane. Spróbuj ponownie później lub otwórz oficjalną stronę wydań.",
  },
  'uk': {
    'update_check_failed':
        "Не вдалося перевірити оновлення. Повторіть спробу; якщо помилка не зникає, завантажте останню версію зі сторінки офіційних випусків.",
    'update_check_network':
        "Не вдалося підключитися до сервера оновлень або минув час очікування. Перевірте мережу та повторіть спробу.",
    'update_check_rate_limited':
        "Сервер оновлень тимчасово обмежив запити. Повторіть спробу пізніше.",
    'update_check_unavailable':
        "Інформація про оновлення недоступна. Повторіть спробу пізніше або відкрийте сторінку офіційних випусків.",
    'update_check_response_too_large':
        "Відповідь оновлення перевищила безпечний ліміт розміру. Перевірте сторінку офіційних випусків на наявність новішої версії.",
    'update_check_invalid_response':
        "Сервер оновлень повернув недійсні дані. Перевірку зупинено. Повторіть спробу пізніше або відкрийте сторінку офіційних випусків.",
  },
  'vi': {
    'update_check_failed':
        "Kiểm tra cập nhật thất bại. Hãy thử lại; nếu vẫn lỗi, hãy tải phiên bản mới nhất từ trang phát hành chính thức.",
    'update_check_network':
        "Không thể kết nối tới máy chủ cập nhật hoặc yêu cầu đã hết thời gian chờ. Hãy kiểm tra mạng và thử lại.",
    'update_check_rate_limited':
        "Máy chủ cập nhật tạm thời giới hạn các yêu cầu cập nhật. Vui lòng thử lại sau.",
    'update_check_unavailable':
        "Thông tin cập nhật không khả dụng. Hãy thử lại sau hoặc mở trang phát hành chính thức.",
    'update_check_response_too_large':
        "Phản hồi cập nhật vượt quá giới hạn kích thước an toàn. Hãy xem trang phát hành chính thức để biết phiên bản mới hơn.",
    'update_check_invalid_response':
        "Máy chủ cập nhật trả về thông tin cập nhật không hợp lệ. Đã dừng kiểm tra. Hãy thử lại sau hoặc mở trang phát hành chính thức.",
  },
  'th': {
    'update_check_failed':
        "ตรวจสอบการอัปเดตไม่สำเร็จ ลองอีกครั้ง หากยังพบปัญหา ให้ดาวน์โหลดเวอร์ชันล่าสุดจากหน้าปล่อยอย่างเป็นทางการ",
    'update_check_network':
        "ไม่สามารถเชื่อมต่อเซิร์ฟเวอร์อัปเดต หรือคำขอหมดเวลา ตรวจสอบเครือข่ายแล้วลองอีกครั้ง",
    'update_check_rate_limited':
        "เซิร์ฟเวอร์อัปเดตจำกัดคำขอชั่วคราว โปรดลองอีกครั้งภายหลัง",
    'update_check_unavailable':
        "ข้อมูลการอัปเดตไม่พร้อมใช้งาน ลองอีกครั้งภายหลังหรือเปิดหน้าปล่อยอย่างเป็นทางการ",
    'update_check_response_too_large':
        "การตอบกลับการอัปเดตมีขนาดเกินขีดจำกัดความปลอดภัย ดูเวอร์ชันใหม่ที่หน้าปล่อยอย่างเป็นทางการ",
    'update_check_invalid_response':
        "เซิร์ฟเวอร์อัปเดตส่งข้อมูลการอัปเดตที่ไม่ถูกต้อง การตรวจสอบถูกหยุดแล้ว ลองอีกครั้งภายหลังหรือเปิดหน้าปล่อยอย่างเป็นทางการ",
  },
};
