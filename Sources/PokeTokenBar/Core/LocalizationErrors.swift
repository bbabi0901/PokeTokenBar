import Foundation

extension L {
    // Resolve at display time so an existing error follows language changes.
    func userFacingError(_ error: any Error) -> String {
        let value = error as NSError
        if value.domain == NSURLErrorDomain {
            return t("네트워크 요청에 실패했다. 연결을 확인하고 다시 시도할 것.", "The network request failed. Check your connection and try again.", "通信に失敗しました。接続を確認して再試行してください。", "La solicitud de red falló. Comprueba la conexión e inténtalo de nuevo.", "La requête réseau a échoué. Vérifiez la connexion et réessayez.", "A solicitação de rede falhou. Verifique a conexão e tente novamente.", "Die Netzwerkanfrage ist fehlgeschlagen. Prüfe die Verbindung und versuche es erneut.", "Сетевой запрос не выполнен. Проверьте подключение и повторите попытку.")
        }
        if value.domain == NSCocoaErrorDomain {
            switch value.code {
            case NSFileReadNoPermissionError, NSFileWriteNoPermissionError:
                return t("파일에 접근할 권한이 없다. 권한이나 저장 위치를 확인할 것.", "File access was denied. Check permissions or choose another location.", "ファイルにアクセスできません。権限または保存先を確認してください。", "Acceso al archivo denegado. Revisa los permisos o elige otra ubicación.", "Accès au fichier refusé. Vérifiez les autorisations ou choisissez un autre emplacement.", "Acesso ao arquivo negado. Verifique as permissões ou escolha outro local.", "Dateizugriff verweigert. Prüfe die Berechtigungen oder wähle einen anderen Speicherort.", "Доступ к файлу запрещён. Проверьте права доступа или выберите другое место.")
            case NSFileWriteOutOfSpaceError:
                return t("저장 공간이 부족하다.", "There is not enough disk space.", "空き容量が不足しています。", "No hay espacio suficiente.", "L’espace disque est insuffisant.", "Não há espaço suficiente.", "Nicht genügend Speicherplatz.", "Недостаточно места на диске.")
            case NSFileReadNoSuchFileError, NSFileNoSuchFileError:
                return t("파일을 찾을 수 없다. 위치를 확인하고 다시 고를 것.", "The file could not be found. Check its location and select it again.", "ファイルが見つかりません。場所を確認して選び直してください。", "No se encontró el archivo. Comprueba su ubicación y selecciónalo de nuevo.", "Fichier introuvable. Vérifiez son emplacement et sélectionnez-le à nouveau.", "Arquivo não encontrado. Verifique o local e selecione novamente.", "Die Datei wurde nicht gefunden. Prüfe den Speicherort und wähle sie erneut aus.", "Файл не найден. Проверьте его расположение и выберите снова.")
            default: break
            }
        }
        return t("작업을 끝내지 못했다. 다시 시도할 것.", "The operation could not be completed. Please try again.", "操作を完了できませんでした。再試行してください。", "No se pudo completar la operación. Inténtalo de nuevo.", "L’opération n’a pas pu être terminée. Veuillez réessayer.", "Não foi possível concluir a operação. Tente novamente.", "Der Vorgang konnte nicht abgeschlossen werden. Bitte versuche es erneut.", "Не удалось выполнить операцию. Повторите попытку.")
    }

    var usageRefreshError: String {
        t("일부 사용량을 불러오지 못했다. 새로고침할 것.", "Some usage could not be loaded. Please refresh again.", "一部の使用量を読み込めませんでした。再度更新してください。", "No se pudo cargar parte del uso. Actualiza de nuevo.", "Certaines données d’utilisation n’ont pas pu être chargées. Actualisez à nouveau.", "Não foi possível carregar parte do uso. Atualize novamente.", "Einige Nutzungsdaten konnten nicht geladen werden. Bitte aktualisiere erneut.", "Часть данных о расходе не загрузилась. Обновите ещё раз.")
    }

}
