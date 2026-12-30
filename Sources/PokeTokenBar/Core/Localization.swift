import Foundation

/// 앱 전체 UI 문자열 — 언어별. 단일 소스(AppLanguage)에서 파생한다.
/// 뷰는 `companion.l.<key>` 로 접근하며, language 변경 시 @Observable 로 자동 재렌더된다.
/// 포켓몬 이름은 PokéAPI 다국어 데이터(EvoLine.localizedName)에서 별도로 온다.
struct L {
    let lang: AppLanguage
    init(_ lang: AppLanguage) { self.lang = lang }

    func t(_ ko: String, _ en: String, _ ja: String, _ es: String, _ fr: String, _ pt: String, _ de: String, _ ru: String) -> String {
        switch lang {
        case .ko: return ko
        case .en: return en
        case .ja: return ja
        case .es: return es
        case .fr: return fr
        case .pt: return pt
        case .de: return de
        case .ru: return ru
        }
    }

    // MARK: 탭
    var home: String { t("홈", "Home", "ホーム", "Inicio", "Accueil", "Início", "Startseite", "Дом") }
    /// 탭 줄의 이름 — 도감 화면 이름(dexTitle)과 같은 말.
    var collection: String { dexTitle }

    var costUnavailable: String { t("계산 불가", "Unavailable", "計算不可", "No disponible", "Indisponible", "Indisponível", "Nicht verfügbar", "Недоступно") }
    var costEstimateHint: String { t("모델 단가로 계산한 추정 비용이다. 실제 청구액이 아니다.", "Estimated from model token rates. This is not the actual bill.", "モデル単価による推定です。実際の請求額ではありません。", "Estimación por tarifas del modelo; no es la factura real.", "Estimation selon les tarifs du modèle, pas une facture.", "Estimativa pelas tarifas do modelo; não é uma fatura.", "Schätzung anhand der Modellpreise, keine Rechnung.", "Оценка по тарифам моделей за токены. Это не счёт.") }
    var costReportedHint: String { t("도구가 기록한 비용이다. 실제 청구액과 다를 수 있다.", "Cost recorded by the tool; it may differ from the actual bill.", "ツールが記録したコストです。実際の請求額とは異なる場合があります。", "Coste registrado por la herramienta; puede diferir de la factura.", "Coût enregistré par l’outil, pouvant différer de la facture.", "Custo registrado pela ferramenta; pode diferir da fatura.", "Vom Tool gemeldete Kosten; die Rechnung kann abweichen.", "Стоимость по данным инструмента; счёт может отличаться.") }
    var costUnavailableHint: String { t("비용 기록이나 단가가 없어 계산할 수 없다.", "No cost record or model rate is available, so it can't be calculated.", "コスト記録や単価がないため計算できません。", "No se puede calcular: falta el coste o la tarifa.", "Calcul impossible : coût ou tarif indisponible.", "Não dá para calcular: falta o custo ou a tarifa.", "Nicht berechenbar: Kostenangabe oder Preis fehlt.", "Рассчитать нельзя: нет записи о стоимости или тарифа.") }
    var costPartialHint: String { t("계산할 수 없는 사용량은 뺐다. 실제 청구액이 아니다.", "Some usage could not be priced and is excluded. This is not an invoice.", "計算できない使用量は除いています。請求額ではありません。", "Excluye el uso sin precio; no es una factura.", "Hors usage non chiffrable, pas une facture.", "Sem o uso não calculável; não é uma fatura.", "Ohne nicht berechenbare Nutzung, keine Rechnung.", "Расход, который не удалось оценить, исключён. Это не счёт.") }

    // MARK: 헤더 (오늘/주/월)
    var todayTokens: String { t("오늘 사용한 토큰", "Today's tokens", "本日のトークン", "Tokens de hoy", "Tokens du jour", "Tokens de hoje", "Heute verbrauchte Tokens", "Токены за сегодня") }
    var today: String { t("오늘", "Today", "今日", "Hoy", "Aujourd'hui", "Hoje", "Heute", "Сегодня") }
    func unattributedClaudeUsage(_ tokens: String) -> String {
        t("이번 달 계정 미확인: \(tokens)", "Not linked to an account this month: \(tokens)", "今月アカウント不明: \(tokens)",
          "Sin cuenta asociada este mes: \(tokens)", "Non rattaché à un compte ce mois-ci : \(tokens)",
          "Sem conta associada neste mês: \(tokens)", "Diesen Monat keinem Konto zugeordnet: \(tokens)", "Без привязки к аккаунту в этом месяце: \(tokens)")
    }
    var thisWeek: String { t("이번 주", "This week", "今週", "Esta semana", "Cette semaine", "Esta semana", "Diese Woche", "Эта неделя") }
    var thisMonth: String { t("이번 달", "This month", "今月", "Este mes", "Ce mois-ci", "Este mês", "Dieser Monat", "Этот месяц") }
    /// 일별 추이 막대 행의 제목. 범위가 "이번 달"임을 문구에 담는다 — 롤링 30일로 읽히면 안 된다.
    /// de 는 "Täglich diesen Monat" 이 캡션 폭을 넘겨 줄바꿈된다(실측 79.5pt vs 66.5pt) →
    /// `weekly` 의 fr "Hebdo" 와 같은 이유로 줄인다. 바로 위 줄이 "Dieser Monat" 이라 문맥은 남는다.
    var dailyTrend: String { t("이번 달 일별", "Daily this month", "今月の日別",
                               "Diario de este mes", "Par jour ce mois-ci", "Diário deste mês",
                               "Täglich",
                               "По дням") }
    var dailyTrendPeriod: String { t("일별 추이 기간", "Daily trend period", "日別推移の期間",
                                     "Período de tendencia diaria", "Période de tendance quotidienne", "Período de tendência diária",
                                     "Täglicher Trendzeitraum",
                                     "Период тренда") }
    var dailyTrend7d: String { t("최근 7일", "Last 7 days", "直近7日",
                                 "Últimos 7 días", "7 derniers jours", "Últimos 7 dias",
                                 "Letzte 7 Tage",
                                 "За 7 дней") }
    var dailyTrend14d: String { t("최근 14일", "Last 14 days", "直近14日",
                                  "Últimos 14 días", "14 derniers jours", "Últimos 14 dias",
                                  "Letzte 14 Tage",
                                  "За 14 дней") }
    var dailyTrend21d: String { t("최근 21일", "Last 21 days", "直近21日",
                                  "Últimos 21 días", "21 derniers jours", "Últimos 21 dias",
                                  "Letzte 21 Tage",
                                  "За 21 день") }
    var dailyTrendMonth: String { t("이번 달", "This month", "今月",
                                    "Este mes", "Ce mois-ci", "Este mês",
                                    "Dieser Monat",
                                    "Этот месяц") }

    func title(for window: DailyTrendWindow) -> String {
        switch window {
        case .d7: return dailyTrend7d
        case .d14: return dailyTrend14d
        case .d21: return dailyTrend21d
        case .month: return dailyTrendMonth
        }
    }
    /// 추이의 최댓값 라벨 — 막대 높이가 상대값이라 절대 스케일을 한 군데는 적어줘야 한다.
    var peakDay: String { t("최다", "Peak", "最多", "Máx.", "Max.", "Máx.", "Max.", "Макс.") }
    /// 최근 16주 히트맵의 제목. 막대 제목보다 짧게 둔다 — 캡션 한 줄에 리드아웃(날짜·토큰·비용)과
    /// 최댓값이 같이 들어가야 한다. 숫자는 `ActivityHeatmapMetrics.weeks` 와 맞춘다
    /// (`ActivityVisualizationTests` 가 대조한다).
    var recentHeatmap: String {
        t("최근 16주", "16 weeks", "16週間", "16 semanas", "16 semaines", "16 semanas", "16 Wochen",
          "16 недель")
    }
    /// 활동 시각화를 클릭으로 바꿀 수 있다는 안내(툴팁). 클릭 순환은 발견성이 낮아
    /// 점(`PageDots`)과 이 툴팁이 유일한 단서다.
    var activitySwitchHint: String {
        t("클릭해서 다른 표시로 전환", "Click to switch the view", "クリックで表示を切り替え",
          "Haz clic para cambiar la vista", "Cliquez pour changer d'affichage",
          "Clique para alternar a exibição", "Zum Wechseln der Ansicht klicken",
          "Нажмите, чтобы сменить вид")
    }

    // MARK: 한도 섹션
    var limitsOfficial: String { t("한도 (공식)", "Limits (official)", "上限（公式）", "Límites (oficial)", "Limites (officiel)", "Limites (oficiais)", "Limits (offiziell)", "Лимиты (официальные)") }
    var fiveHourNotStarted: String { t("다음 메시지부터 시작", "Starts with your next message", "次のメッセージから開始", "Empieza con tu próximo mensaje", "Démarre au prochain message", "Começa na próxima mensagem", "Beginnt mit der nächsten Nachricht", "Начнётся со следующего сообщения") }
    var fiveHourSession: String { t("5시간 세션", "5-hour session", "5時間セッション", "Sesión de 5 horas", "Session de 5 h", "Sessão de 5 horas", "5-Stunden-Sitzung", "5-часовая сессия") }
    var weekly: String { t("주간", "Weekly", "週間", "Semanal", "Hebdo", "Semanal", "Wöchentlich", "Неделя") }
    var weeklyOpus: String { t("주간 Opus", "Weekly Opus", "週間 Opus", "Opus semanal", "Opus hebdo", "Opus semanal", "Opus – wöchentlich", "Opus — неделя") }
    var weeklySonnet: String { t("주간 Sonnet", "Weekly Sonnet", "週間 Sonnet", "Sonnet semanal", "Sonnet hebdo", "Sonnet semanal", "Sonnet – wöchentlich", "Sonnet — неделя") }
    var claudeCurrentBlock: String { t("Claude 현재 5h 블록", "Claude current 5h block", "Claude 現在の5hブロック", "Bloque actual de 5h de Claude", "Bloc 5 h actuel de Claude", "Bloco atual de 5h do Claude", "Aktueller 5-Stunden-Block von Claude", "Текущий 5-часовой блок Claude") }
    var reset: String { t("리셋", "Reset", "リセット", "Reinicio", "Réinit.", "Renovação", "Zurücksetzen", "Сброс") }
    /// 페이스 눈금 툴팁. "적정 사용량"으로 부르지 않는다 — 덜 쓰라는 권고가 아니라 "이 속도면 리셋
    /// 전에 소진된다"는 기준선이고, 창을 다 채워 쓸 이유가 없는 날에 규범으로 읽히면 안 된다.
    func paceHint(_ percent: String) -> String {
        t("고르게 썼다면 지금 \(percent)",
          "At an even pace: \(percent) now",
          "均等に使っていれば今は \(percent)",
          "Con un consumo uniforme: \(percent) ahora",
          "À rythme régulier : \(percent) maintenant",
          "Com consumo uniforme: \(percent) agora",
          "Bei gleichmäßigem Verbrauch jetzt \(percent)",
          "При равномерном расходе сейчас \(percent)")
    }
    /// 페이스 대비 단계 이름. paceHint 와 같은 이유로 "적정"처럼 규범적인 말은 피하고
    /// 소진 속도만 묘사한다.
    func paceTier(_ tier: PaceTier) -> String {
        switch tier {
        case .wayUnder: return t("여유 많음", "Well under pace", "かなり余裕", "Muy por debajo del ritmo", "Bien sous le rythme", "Bem abaixo do ritmo", "Deutlich unter Tempo", "Намного медленнее темпа")
        case .under: return t("여유", "Under pace", "余裕あり", "Por debajo del ritmo", "Sous le rythme", "Abaixo do ritmo", "Unter Tempo", "Медленнее темпа")
        case .onPace: return t("페이스대로", "On pace", "ペース通り", "Al ritmo", "Dans le rythme", "No ritmo", "Im Tempo", "В темпе")
        case .slightlyOver: return t("조금 빠름", "Slightly fast", "やや速い", "Algo rápido", "Un peu rapide", "Um pouco rápido", "Etwas schnell", "Чуть быстрее")
        case .over: return t("빠름", "Fast", "速い", "Rápido", "Rapide", "Rápido", "Schnell", "Быстро")
        case .wayOver: return t("매우 빠름", "Very fast", "とても速い", "Muy rápido", "Très rapide", "Muito rápido", "Sehr schnell", "Очень быстро")
        }
    }
    /// 페이스 대비 차이(%p). **쓴 양**으로 말한다 — "앞섬/위" 같은 위치 표현은 잔량 모드에서
    /// 채움이 마커보다 짧게 그려질 때 방향이 반대로 읽힌다(#286 부류). 0 이면 문구 없음.
    /// 유럽어는 단계 이름("Under pace")이 이미 "페이스"를 말하므로 여기선 반복하지 않는다.
    func paceDelta(_ points: Int) -> String? {
        if points > 0 {
            return t("페이스보다 \(points)%p 더 씀", "\(points) pts more used", "ペースより\(points)pt多く使用",
                     "\(points) pts más de uso", "\(points) pts de plus utilisés",
                     "\(points) p.p. a mais de uso", "\(points) Pkt. mehr verbraucht", "потрачено на \(points) п.п. больше")
        }
        if points < 0 {
            let n = -points
            return t("페이스보다 \(n)%p 덜 씀", "\(n) pts less used", "ペースより\(n)pt少なく使用",
                     "\(n) pts menos de uso", "\(n) pts de moins utilisés",
                     "\(n) p.p. a menos de uso", "\(n) Pkt. weniger verbraucht", "потрачено на \(n) п.п. меньше")
        }
        return nil
    }
    var limitReached: String { t("한도 도달", "Limit reached", "上限到達", "Límite alcanzado", "Limite atteinte", "Limite atingido", "Limit erreicht", "Лимит исчерпан") }
    var personalSpendLimit: String { t("개인 사용 한도", "Personal spend limit", "個人利用上限", "Límite de gasto personal", "Limite de dépense personnelle", "Limite de gasto pessoal", "Persönliches Ausgabenlimit", "Личный лимит расходов") }
    var staleLimits: String { t("갱신 지연", "Stale", "更新遅延", "Desactualizado", "Périmé", "Desatualizado", "Nicht aktuell", "Устарело") }
    var refresh: String { t("갱신", "Refresh", "更新", "Actualizar", "Actualiser", "Atualizar", "Aktualisieren", "Обновить") }
    var limitsTapToLoad: String { t("공식 한도 불러오기", "Load official limits", "公式上限を読み込む", "Cargar límites oficiales", "Charger les limites officielles", "Carregar limites oficiais", "Offizielle Limits laden", "Загрузить официальные лимиты") }

    /// 프로바이더 상태 페이지 인시던트 지표 → 현지화 라벨(표시 전용).
    func providerStatusLabel(_ indicator: ProviderStatusIndicator) -> String {
        switch indicator {
        case .operational: return t("정상", "Operational", "正常", "Operativo", "Opérationnel", "Operacional", "Betriebsbereit", "Работает штатно")
        case .minor:       return t("일부 장애", "Minor issues", "一部障害", "Problemas menores", "Problèmes mineurs", "Problemas menores", "Kleinere Störungen", "Небольшие сбои")
        case .major:       return t("장애", "Major outage", "障害", "Interrupción grave", "Panne majeure", "Interrupção grave", "Großer Ausfall", "Серьёзный сбой")
        case .critical:    return t("심각한 장애", "Critical outage", "重大障害", "Interrupción crítica", "Panne critique", "Interrupção crítica", "Kritischer Ausfall", "Критический сбой")
        case .maintenance: return t("점검 중", "Maintenance", "メンテナンス", "Mantenimiento", "Maintenance", "Manutenção", "Wartung", "Техобслуживание")
        case .unknown:     return t("상태 불명", "Status unknown", "状態不明", "Estado desconocido", "État inconnu", "Status desconhecido", "Status unbekannt", "Статус неизвестен")
        }
    }
    func plan(_ p: String) -> String { t("플랜 \(p)", "Plan \(p)", "プラン \(p)", "Plan \(p)", "Forfait \(p)", "Plano \(p)", "Tarif \(p)", "Тариф \(p)") }
    func limitsAccount(_ a: String) -> String { t("계정 \(a)", "Account \(a)", "アカウント \(a)", "Cuenta \(a)", "Compte \(a)", "Conta \(a)", "Konto \(a)", "Аккаунт \(a)") }
    func forecastReach(_ time: String) -> String {
        t("현재 속도면 \(time) 한도 도달", "At current rate, limit hit at \(time)", "現在のペースで \(time) に上限到達", "Al ritmo actual, límite alcanzado a las \(time)", "À ce rythme, limite atteinte à \(time)", "No ritmo atual, limite atingido às \(time)", "Bei diesem Tempo erreichst du das Limit um \(time)", "При текущем темпе лимит будет исчерпан в \(time)")
    }
    var forecastNoReach: String {
        t("현재 속도로는 리셋 전 한도 도달 없음", "Won't hit limit before reset at current rate", "現在のペースではリセット前に上限到達なし", "Al ritmo actual, no alcanzarás el límite antes del reinicio", "À ce rythme, tu n'atteindras pas la limite avant la réinit.", "No ritmo atual, você não vai bater o limite antes da renovação", "Bei diesem Tempo erreichst du das Limit nicht vor dem Zurücksetzen", "При текущем темпе лимита хватит до сброса")
    }

    /// Claude oauth/usage 신형 limits[] 엔트리 이름 — kind + 모델 스코프 기반.
    func claudeLimitEntry(kind: String?, model: String?) -> String {
        switch kind {
        case "session": return fiveHourSession
        case "weekly_all": return weekly
        case "weekly_scoped":
            // 모델명이 없으면 레거시 "주간" 행과 이름이 겹치므로 scoped 임을 구분 표기
            guard let model else { return t("주간 (모델별)", "Weekly (scoped)", "週間（モデル別）", "Semanal (por modelo)", "Hebdo (par modèle)", "Semanal (por modelo)", "Wöchentlich (pro Modell)", "Неделя (по моделям)") }
            return t("주간 \(model)", "Weekly \(model)", "週間 \(model)", "Semanal \(model)", "Hebdo \(model)", "Semanal \(model)", "\(model) – wöchentlich", "\(model) — неделя")
        default:
            let base = kind ?? "limit"
            let name = model.map { " \($0)" } ?? ""
            return base.replacingOccurrences(of: "_", with: " ") + name
        }
    }

    /// Codex 한도 윈도우 이름 (windowDurationMins 기반). 알림·팝오버 공통.
    func codexWindow(_ mins: Int?) -> String {
        switch mins {
        case 300: return fiveHourSession
        case 10_080: return weekly
        case let m? where m >= 60 && m % 60 == 0:
            let h = m / 60
            return t("\(h)시간", "\(h)h", "\(h)時間", "\(h)h", "\(h) h", "\(h)h", "\(h) Std.", "\(h) ч")
        case let m?: return t("\(m)분", "\(m)m", "\(m)分", "\(m)m", "\(m) min", "\(m) min", "\(m) Min.", "\(m) мин")
        case nil: return t("한도", "Limit", "上限", "Límite", "Limite", "Limite", "Limit", "Лимит")
        }
    }

    /// Antigravity 한도 그룹 및 윈도우 이름
    var antigravityGeminiGroup: String { t("Gemini 모델군", "Gemini Models", "Gemini モデル群", "Modelos Gemini", "Modèles Gemini", "Modelos Gemini", "Gemini-Modelle", "Модели Gemini") }
    var antigravityThirdPartyGroup: String { t("Claude & GPT 모델군", "Claude & GPT Models", "Claude & GPT モデル群", "Modelos Claude y GPT", "Modèles Claude et GPT", "Modelos Claude e GPT", "Claude- & GPT-Modelle", "Модели Claude и GPT") }
    /// API `displayName` ("Gemini Models", "Claude and GPT models", …) → 앱 언어 라벨.
    /// 팝오버·한도 알림·사탕 알림·펫 버블이 같은 매핑을 써야 한 화면 두 언어가 안 난다(#322).
    /// 판정은 `AntigravityRateLimitStatus.geminiGroup` / `thirdPartyGroup` 과 같은 축(gemini /
    /// claude|gpt|3p). 모르는 이름은 API 문자열을 그대로 둔다.
    func antigravityGroupTitle(_ displayName: String) -> String {
        if displayName.localizedCaseInsensitiveContains("gemini") { return antigravityGeminiGroup }
        if displayName.localizedCaseInsensitiveContains("claude")
            || displayName.localizedCaseInsensitiveContains("gpt")
            || displayName.localizedCaseInsensitiveContains("3p") {
            return antigravityThirdPartyGroup
        }
        return displayName
    }
    func antigravityWindow(window: String?, bucketId: String) -> String {
        if window == "5h" || bucketId.contains("5h") {
            return fiveHourSession
        }
        if window == "weekly" || bucketId.contains("weekly") {
            return weekly
        }
        return t("한도", "Limit", "上限", "Límite", "Limite", "Limite", "Limit", "Лимит")
    }

    // MARK: 푸터
    var refreshNow: String { t("지금 새로고침", "Refresh now", "今すぐ更新", "Actualizar ahora", "Actualiser maintenant", "Atualizar agora", "Jetzt aktualisieren", "Обновить сейчас") }
    var updated: String { t("갱신", "Updated", "更新", "Actualizado", "Mis à jour", "Atualizado", "Aktualisiert", "Обновлено") }
    var settings: String { t("설정", "Settings", "設定", "Ajustes", "Réglages", "Ajustes", "Einstellungen", "Настройки") }
    var tokenInput: String { t("입력", "Input", "入力", "Entrada", "Entrée", "Entrada", "Eingabe", "Ввод") }
    var tokenOutput: String { t("출력", "Output", "出力", "Salida", "Sortie", "Saída", "Ausgabe", "Вывод") }
    var tokenCacheWrite: String { t("캐시 쓰기", "Cache write", "キャッシュ書込", "Escritura caché", "Écriture cache", "Gravação cache", "Cache schreiben", "Запись в кэш") }
    var tokenCacheRead: String { t("캐시 읽기", "Cache read", "キャッシュ読込", "Lectura caché", "Lecture cache", "Leitura cache", "Cache lesen", "Чтение кэша") }
    var firstLaunchImportFailed: String {
        t("PokeTokenBar의 데이터를 복사하지 못했다. 원본은 그대로다. 앱을 다시 켜면 다시 시도한다.",
          "Couldn't copy the data from PokeTokenBar. The original is unchanged. Open the app again to retry.",
          "PokeTokenBar のデータをコピーできませんでした。元のデータはそのままです。アプリを開き直すと再試行します。",
          "No se pudieron copiar los datos de PokeTokenBar. El original no ha cambiado. Vuelve a abrir la app para reintentarlo.",
          "Impossible de copier les données de PokeTokenBar. L'original est intact. Rouvre l'app pour réessayer.",
          "Não foi possível copiar os dados do PokeTokenBar. O original não mudou. Abra o app de novo para tentar outra vez.",
          "Die Daten von PokeTokenBar konnten nicht kopiert werden. Das Original ist unverändert. Öffne die App erneut, um es noch einmal zu versuchen.",
          "Не удалось скопировать данные из PokeTokenBar. Оригинал не изменён. Откройте приложение снова, чтобы повторить.")
    }
    var evolutionScrollPrevious: String { t("이전 진화 보기", "Show previous evolutions", "前の進化を見る", "Ver evoluciones anteriores", "Voir les évolutions précédentes", "Ver evoluções anteriores", "Vorherige Entwicklungen anzeigen", "Показать предыдущие эволюции") }
    var evolutionScrollNext: String { t("다음 진화 보기", "Show next evolutions", "次の進化を見る", "Ver evoluciones siguientes", "Voir les évolutions suivantes", "Ver próximas evoluções", "Nächste Entwicklungen anzeigen", "Показать следующие эволюции") }

    var dexFacingFront: String { t("앞모습", "Front view", "前から", "Vista frontal", "Vue de face", "Vista frontal", "Vorderansicht", "Спереди") }
    var dexFacingBack: String { t("뒷모습", "Back view", "後ろから", "Vista trasera", "Vue de dos", "Vista traseira", "Rückansicht", "Сзади") }
    var back: String { t("뒤로", "Back", "戻る", "Atrás", "Retour", "Voltar", "Zurück", "Назад") }

    // MARK: Usage recap
    var recapOpen: String { t("사용량 돌아보기", "Usage recap", "使用量のふりかえり", "Resumen de uso", "Récap d'utilisation", "Resumo de uso", "Nutzungsrückblick", "Итоги расхода") }
    var recapDetails: String { t("상세", "Details", "詳細", "Detalle", "Détails", "Detalhes", "Details", "Детали") }
    var recapTokensUnit: String { t("토큰", "tokens", "トークン", "tokens", "tokens", "tokens", "Tokens", "токенов") }
    func recapScopeName(_ scope: RecapScope) -> String {
        switch scope {
        case .week: t("주간", "Week", "週", "Semana", "Semaine", "Semana", "Woche", "Неделя")
        case .month: t("월간", "Month", "月", "Mes", "Mois", "Mês", "Monat", "Месяц")
        case .year: t("연간", "Year", "年", "Año", "Année", "Ano", "Jahr", "Год")
        }
    }
    /// Shown under a running period, whose chip compares the same number of days.
    func recapCompareSoFar(_ scope: RecapScope) -> String {
        switch scope {
        case .week: t("지난주 같은 기간과 비교", "Compared with the same days last week", "先週の同じ期間と比較",
                      "Comparado con los mismos días de la semana pasada", "Comparé aux mêmes jours de la semaine dernière",
                      "Comparado com os mesmos dias da semana passada", "Verglichen mit denselben Tagen der Vorwoche", "По сравнению с теми же днями прошлой недели")
        case .month: t("지난달 같은 기간과 비교", "Compared with the same days last month", "先月の同じ期間と比較",
                       "Comparado con los mismos días del mes pasado", "Comparé aux mêmes jours du mois dernier",
                       "Comparado com os mesmos dias do mês passado", "Verglichen mit denselben Tagen des Vormonats", "По сравнению с теми же днями прошлого месяца")
        case .year: t("작년 같은 기간과 비교", "Compared with the same days last year", "昨年の同じ期間と比較",
                      "Comparado con los mismos días del año pasado", "Comparé aux mêmes jours de l'an dernier",
                      "Comparado com os mesmos dias do ano passado", "Verglichen mit denselben Tagen des Vorjahres", "По сравнению с теми же днями прошлого года")
        }
    }
    func recapCurrentPeriod(_ scope: RecapScope) -> String {
        switch scope {
        case .week: thisWeek
        case .month: thisMonth
        case .year: t("올해", "This year", "今年", "Este año", "Cette année", "Este ano", "Dieses Jahr", "Этот год")
        }
    }
    var recapPrevious: String { t("이전", "Previous", "前へ", "Anterior", "Précédent", "Anterior", "Vorherige", "Назад") }
    var recapNext: String { t("다음", "Next", "次へ", "Siguiente", "Suivant", "Próximo", "Nächste", "Вперёд") }
    var recapBestDay: String { t("최고의 날", "Best day", "最高の日", "Mejor día", "Meilleur jour", "Melhor dia", "Bester Tag", "Лучший день") }
    var recapActiveDays: String { t("활동한 날", "Active days", "稼働日", "Días activos", "Jours actifs", "Dias ativos", "Aktive Tage", "Активных дней") }
    var recapBestStreak: String { t("최장 연속", "Best streak", "最長連続", "Mejor racha", "Meilleure série", "Melhor sequência", "Beste Serie", "Лучшая серия") }
    /// Current-streak badge tooltip. The number sits inside the sentence, so word order is left to
    /// each language.
    func streakDays(_ count: Int) -> String {
        t("\(count)일 연속 사용", "\(count)-day streak", "\(count)日連続", "Racha de \(count) días",
          "Série de \(count) jours", "\(count) dias seguidos", "\(count) Tage in Folge",
          "\(count) дн. подряд")
    }
    /// The same while today has no usage yet: the run is intact but ends yesterday. Says what keeps
    /// it going instead of implying it is already lost.
    func streakDaysPending(_ count: Int) -> String {
        t("\(count)일 연속 (오늘은 아직)", "\(count)-day streak (not yet today)",
          "\(count)日連続（今日はまだ）", "Racha de \(count) días (hoy aún no)",
          "Série de \(count) jours (pas encore aujourd'hui)",
          "\(count) dias seguidos (hoje ainda não)",
          "\(count) Tage in Folge (heute noch nicht)",
          "\(count) дн. подряд (сегодня ещё нет)")
    }
    var recapNoData: String { t("기록 없음", "no data", "記録なし", "sin datos", "pas de données", "sem dados", "keine Daten", "нет данных") }
    func recapDays(_ count: Int) -> String {
        t("\(count)일", "\(count)d", "\(count)日", "\(count) d", "\(count) j", "\(count) d", "\(count) T", "\(count) дн.")
    }
    func recapBestDayLine(_ day: String, _ tokens: String) -> String {
        t("가장 많이 쓴 날: \(day), \(tokens) 토큰",
          "Your best day was \(day): \(tokens) tokens.",
          "最高の日は \(day)、\(tokens) トークン。",
          "Tu mejor día fue el \(day): \(tokens) tokens.",
          "Ton meilleur jour, c'était \(day) : \(tokens) tokens.",
          "Seu melhor dia foi \(day): \(tokens) tokens.",
          "Dein bester Tag war \(day): \(tokens) Tokens.",
          "Лучший день: \(day), токенов: \(tokens).")
    }

    var generalSectionTitle: String { t("일반", "General", "一般", "General", "Général", "Geral", "Allgemein", "Основные") }
    var menuBarSectionTitle: String { t("메뉴바에 표시", "Show in menu bar", "メニューバーに表示", "Mostrar en la barra de menús", "Afficher dans la barre des menus", "Mostrar na barra de menus", "In der Menüleiste anzeigen", "Показывать в строке меню") }
    var advancedSectionTitle: String { t("고급", "Advanced", "詳細", "Avanzado", "Avancé", "Avançado", "Erweitert", "Дополнительно") }
    var advancedDisclosureLabel: String { t("고급 설정 · 진단", "Advanced · diagnostics", "詳細設定・診断", "Avanzado · diagnóstico", "Avancé · diagnostics", "Avançado · diagnóstico", "Erweitert · Diagnose", "Дополнительно · диагностика") }
    var aboutSupportSectionTitle: String { t("정보 & 지원", "About & Support", "情報とサポート", "Acerca de y soporte", "À propos et assistance", "Sobre e suporte", "Info & Support", "О приложении и поддержка") }
    var quit: String { t("종료", "Quit", "終了", "Salir", "Quitter", "Encerrar", "Beenden", "Завершить") }

    // MARK: 설정
    var refreshInterval: String { t("새로고침 간격", "Refresh interval", "更新間隔", "Intervalo de actualización", "Intervalle d'actualisation", "Intervalo de atualização", "Aktualisierungsintervall", "Интервал обновления") }
    var language: String { t("언어", "Language", "言語", "Idioma", "Langue", "Idioma", "Sprache", "Язык") }
    var menuBarItems: String { t("메뉴바 표시 항목 (복수 선택)", "Menu bar items (multi-select)", "メニューバー表示項目（複数選択）", "Elementos de la barra de menús (selección múltiple)", "Éléments de la barre des menus (sélection multiple)", "Itens da barra de menus (seleção múltipla)", "Elemente der Menüleiste (Mehrfachauswahl)", "Элементы строки меню (можно несколько)") }
    var todayTokensShort: String { t("오늘 토큰", "Today's tokens", "本日のトークン", "Tokens de hoy", "Tokens du jour", "Tokens de hoje", "Heutige Tokens", "Токены за сегодня") }
    var todayCost: String { t("오늘 비용 ($)", "Today's cost ($)", "本日のコスト ($)", "Coste de hoy ($)", "Coût du jour ($)", "Custo de hoje ($)", "Heutige Kosten ($)", "Стоимость за сегодня ($)") }
    var limitPercent: String { t("한도 %", "Limit %", "上限 %", "Límite %", "Limite %", "Limite %", "Limit %", "Лимит, %") }
    var pokemonGrowthPercent: String {
        t("포켓몬 성장률", "Pokémon growth %", "ポケモンの成長率", "Crecimiento del Pokémon %",
          "Croissance du Pokémon %", "Crescimento do Pokémon %", "Pokémon-Wachstum %", "Рост покемона, %")
    }
    var pokemonGrowthPercentHint: String {
        t("키우는 알의 부화 또는 포켓몬의 다음 진화 진행률",
          "Progress toward hatching or your companion's next evolution",
          "育てているタマゴの孵化、またはポケモンの次の進化までの進捗",
          "Progreso hasta la eclosión o la próxima evolución de tu compañero",
          "Progression vers l'éclosion ou la prochaine évolution de ton compagnon",
          "Progresso até a eclosão ou a próxima evolução do seu companheiro",
          "Fortschritt bis zum Schlüpfen oder zur nächsten Entwicklung deines Begleiters",
          "Прогресс до вылупления или следующей эволюции вашего покемона")
    }
    func menuGrowthProgress(_ percent: Int, isEgg: Bool) -> String {
        if isEgg {
            return t("부화 \(percent)%", "Hatch \(percent)%", "孵化 \(percent)%", "Eclosión \(percent)%",
                     "Éclosion \(percent)%", "Eclosão \(percent)%", "Schlüpfen \(percent)%", "Вылупление \(percent)%")
        }
        return t("성장 \(percent)%", "Growth \(percent)%", "成長 \(percent)%", "Crecimiento \(percent)%",
                 "Croissance \(percent)%", "Crescimento \(percent)%", "Wachstum \(percent)%", "Рост \(percent)%")
    }
    var menuLimitColor: String {
        t("퍼센트 색상", "Percent color", "パーセントの色", "Color del porcentaje", "Couleur du pourcentage",
          "Cor da porcentagem", "Prozentfarbe", "Цвет процентов")
    }
    var menuLimitColorHint: String {
        t("팝오버 한도 게이지와 같은 색", "Same colors as the popover limit gauges",
          "ポップオーバーの上限ゲージと同じ色", "Los mismos colores que los medidores de límite",
          "Les mêmes couleurs que les jauges de limite", "As mesmas cores dos medidores de limite",
          "Dieselben Farben wie die Limit-Balken",
          "Те же цвета, что у шкал лимитов во всплывающем окне")
    }
    func menuLimitColorMode(_ mode: UsageStore.MenuLimitColorMode) -> String {
        switch mode {
        case .gauge:
            return t("게이지와 같게", "Match gauges", "ゲージと同じ", "Como los medidores",
                     "Comme les jauges", "Como os medidores", "Wie die Balken", "Как у шкал")
        case .attention:
            return t("주의 단계만", "Only when fast", "速いときだけ", "Solo si va rápido",
                     "Seulement si rapide", "Só quando rápido", "Nur wenn schnell", "Только при быстром темпе")
        case .off:
            return t("끔", "Off", "オフ", "Desactivado", "Désactivé", "Desligado", "Aus", "Выкл.")
        }
    }
    var animationQualityLabel: String { t("애니메이션", "Animation", "アニメーション", "Animación", "Animation", "Animação", "Animation", "Анимация") }
    var animationQualityHint: String {
        t("부드러울수록 배터리를 더 쓴다", "Smoother uses more battery",
          "滑らかにするとバッテリー消費が増えます", "Más fluido consume más batería",
          "Plus fluide consomme plus de batterie", "Mais fluido consome mais bateria",
          "Flüssigere Animationen verbrauchen mehr Batterie",
          "Чем плавнее, тем больше расход батареи")
    }
    var animationPowerSaver: String { t("배터리 절약", "Power saver", "バッテリー優先", "Ahorro de batería", "Économie d'énergie", "Economia de bateria", "Energiesparmodus", "Экономия энергии") }
    var animationBalanced: String { t("기본", "Balanced", "標準", "Equilibrado", "Équilibré", "Equilibrado", "Ausgewogen", "Баланс") }
    var animationSmooth: String { t("부드럽게", "Smooth", "滑らか", "Fluido", "Fluide", "Fluido", "Flüssig", "Плавность") }
    var limitDisplayModeLabel: String { t("한도 표시 방식", "Limit display", "上限の表示", "Visualización del límite", "Affichage de la limite", "Exibição do limite", "Limit-Anzeige", "Показ лимитов") }
    var limitDisplayUsed: String { t("사용량", "Used", "使用量", "Usado", "Utilisé", "Usado", "Verbraucht", "Потрачено") }
    var limitDisplayRemaining: String { t("남은 양", "Remaining", "残量", "Restante", "Restant", "Restante", "Verbleibend", "Осталось") }
    /// 팝오버 한도 행의 remaining 모드 표시 — %에 자기설명 접미사를 붙인다.
    func percentRemaining(_ percent: String) -> String {
        t("\(percent) 남음", "\(percent) left", "残り\(percent)", "\(percent) restante", "\(percent) restant", "\(percent) restante", "\(percent) übrig", "осталось \(percent)")
    }
    var allOffHint: String { t("전부 끄면 캐릭터만 표시한다", "All off shows only the character", "すべてオフにするとキャラクターのみ表示", "Si desactivas todo, solo se mostrará el personaje", "Tout désactiver n'affiche que le personnage", "Se desativar tudo, só o personagem aparece", "Wenn du alles ausschaltest, wird nur das Pokémon angezeigt", "Если всё выключить, будет виден только персонаж") }
    // MARK: 대표 포켓몬
    var representativeBadge: String { t("대표", "Representative", "代表", "Representante", "Représentatif", "Representante", "Repräsentativ", "Основной") }
    // MARK: 플로팅 펫
    var floatingPetSectionTitle: String { t("플로팅 펫", "Floating Pet", "フローティングペット", "Mascota flotante", "Compagnon flottant", "Mascote flutuante", "Schwebendes Pokémon", "Питомец на экране") }
    var floatingPetEnableLabel: String { t("플로팅 펫 표시", "Show floating pet", "フローティングペットを表示", "Mostrar mascota flotante", "Afficher le compagnon flottant", "Mostrar mascote flutuante", "Schwebendes Pokémon anzeigen", "Показывать питомца на экране") }
    var floatingPetHint: String {
        t("드래그해서 옮길 수 있다",
          "Drag to reposition",
          "ドラッグで移動できます",
          "Arrástralo para moverlo",
          "Fais-le glisser pour le déplacer",
          "Arraste para reposicionar",
          "Zieh es an die gewünschte Stelle",
          "Перетащите, чтобы переместить")
    }
    var floatingPetSizeLabel: String { t("크기", "Size", "サイズ", "Tamaño", "Taille", "Tamanho", "Größe", "Размер") }
    /// 푸터 눈 아이콘의 툴팁(켜져 있을 때) — 켜는 쪽 문구는 floatingPetEnableLabel 을 그대로 쓴다.
    var floatingPetHideLabel: String {
        t("플로팅 펫 숨기기", "Hide floating pet", "フローティングペットを隠す", "Ocultar mascota flotante",
          "Masquer le compagnon flottant", "Ocultar mascote flutuante", "Schwebendes Pokémon ausblenden", "Скрыть питомца")
    }
    /// 지금은 한도 알림만 말풍선으로 뜨지만, 알림 종류가 늘어도 이 라벨은 그대로 쓴다.
    var floatingPetBubbleAlertsLabel: String {
        t("말풍선으로 알림 받기", "Show notifications as bubbles", "通知を吹き出しで表示", "Mostrar notificaciones como globos", "Afficher les notifications en bulles", "Mostrar notificações em balões", "Benachrichtigungen als Sprechblasen anzeigen", "Показывать уведомления в облачке")
    }
    var floatingPetMenuOpen: String { t("토큰 바 열기", "Open Token Bar", "トークンバーを開く", "Abrir Token Bar", "Ouvrir Token Bar", "Abrir o Token Bar", "Token Bar öffnen", "Открыть Token Bar") }
    var floatingPetMenuHide: String {
        t("플로팅 펫 끄기", "Turn off floating pet", "フローティングペットをオフ", "Desactivar mascota flotante", "Désactiver le compagnon flottant", "Desativar mascote flutuante", "Schwebendes Pokémon ausschalten", "Выключить питомца на экране")
    }
    var floatingPetHeartsLabel: String {
        t("펫이 기분 좋아한다", "Your pet is happy", "ペットが喜んでいます", "Tu mascota está feliz", "Votre compagnon est content", "Seu mascote está feliz", "Dein Pokémon freut sich", "Питомцу приятно")
    }
    func floatingPetHoverTokensOnly(_ tokens: String) -> String {
        t("오늘 \(tokens) 토큰", "Today: \(tokens) tokens", "今日: \(tokens) トークン", "Hoy: \(tokens) tokens", "Aujourd'hui : \(tokens) tokens", "Hoje: \(tokens) tokens", "Heute: \(tokens) Tokens", "Токенов сегодня: \(tokens)")
    }
    func floatingPetHoverWithLimit(_ tokens: String, _ percent: String) -> String {
        t("오늘 \(tokens) 토큰 (한도 \(percent))",
          "Today: \(tokens) tokens (limit \(percent))",
          "今日: \(tokens) トークン（上限 \(percent)）",
          "Hoy: \(tokens) tokens (límite \(percent))",
          "Aujourd'hui : \(tokens) tokens (limite \(percent))",
          "Hoje: \(tokens) tokens (limite \(percent))",
          "Heute: \(tokens) Tokens (Limit \(percent))",
          "Токенов сегодня: \(tokens) (лимит \(percent))")
    }
    var floatingPetDisplayModeLabel: String {
        t("보여 줄 포켓몬", "Pet shows", "表示するポケモン", "Pokémon mostrado", "Pokémon affiché",
          "Pokémon exibido", "Angezeigtes Pokémon", "Показывать покемона")
    }
    var floatingPetDisplayModeRepresentative: String {
        t("대표 고정", "Representative", "代表を固定", "Representante fijo", "Représentant fixe",
          "Representante fixo", "Stets der Vertreter", "Всегда главный")
    }
    var floatingPetDisplayModeRandom: String {
        t("파티에서 랜덤", "Random from party", "パーティからランダム", "Aleatorio del equipo", "Au hasard dans l’équipe",
          "Aleatório da equipe", "Zufällig aus dem Team", "Случайный из команды")
    }
    var floatingPetAgentActivityLabel: String {
        t("에이전트 활동에 반응", "React to agent activity", "エージェントの動きに反応", "Reaccionar a la actividad del agente",
          "Réagir à l’activité de l’agent", "Reagir à atividade do agente", "Auf Agent-Aktivität reagieren", "Реагировать на работу агента")
    }
    var floatingPetAgentActivityHint: String {
        t("poketokenbarv2:// 링크로 펫을 움직인다",
          "Coding agents trigger it with poketokenbarv2:// links",
          "コーディングエージェントが poketokenbarv2:// リンクで動かします",
          "Los agentes de código lo activan con enlaces poketokenbarv2://",
          "Les agents de code le pilotent via des liens poketokenbarv2://",
          "Agentes de código o acionam com links poketokenbarv2://",
          "Coding-Agents steuern es über poketokenbarv2://-Links",
          "Агенты управляют питомцем через ссылки poketokenbarv2://")
    }
    var agentWaitingTitle: String {
        t("에이전트가 기다린다", "Your agent needs you", "エージェントが呼んでいます", "Tu agente te necesita",
          "Ton agent a besoin de toi", "Seu agente precisa de você", "Dein Agent braucht dich", "Агент ждёт вас")
    }
    var agentWaitingDefaultBody: String {
        t("입력을 기다리고 있다.", "It's waiting for your input.", "入力を待っています。", "Está esperando tu respuesta.",
          "Il attend ta réponse.", "Está aguardando sua resposta.", "Er wartet auf deine Eingabe.", "Он ждёт вашего ответа.")
    }
    var agentDoneTitle: String { t("완료!", "Done!", "完了！", "¡Listo!", "Terminé !", "Pronto!", "Fertig!", "Готово!") }
    /// After an agent's label in the bubble title: "<label> · waiting".
    var agentWaitingStatus: String {
        t("대기 중", "waiting", "待機中", "espera", "attend", "aguarda", "wartet", "ждёт")
    }
    var agentDoneStatus: String { t("완료", "done", "完了", "listo", "terminé", "pronto", "fertig", "готово") }

    var agentDoneDefaultBody: String {
        t("에이전트가 작업을 마쳤다.", "Your agent finished its task.", "エージェントの作業が終わりました。", "Tu agente terminó su tarea.",
          "Ton agent a terminé sa tâche.", "Seu agente concluiu a tarefa.", "Dein Agent ist fertig.", "Агент завершил задачу.")
    }

    var disableKeychain: String { t("Keychain 접근 끄기", "Disable Keychain access", "Keychainアクセスを無効化", "Desactivar acceso a Keychain", "Désactiver l'accès au Keychain", "Desativar acesso ao Keychain", "Keychain-Zugriff deaktivieren", "Отключить доступ к Связке ключей") }
    var disableKeychainHint: String { t("Keychain 팝업을 막는다. 공식 한도는 표시하지 않는다.", "Stops Keychain permission pop-ups. Official limits are not shown.", "Keychain許可のポップアップを止めます。公式上限は表示しません。", "Bloquea los avisos de permiso de Keychain. No se muestran los límites oficiales.", "Bloque les pop-ups d'autorisation Keychain. Les limites officielles ne sont pas affichées.", "Bloqueia os avisos de permissão do Keychain. Os limites oficiais não são mostrados.", "Verhindert Keychain-Berechtigungsfenster. Offizielle Limits werden nicht angezeigt.", "Блокирует запросы доступа к Связке ключей. Официальные лимиты не показываются.") }
    var refreshLimitToken: String { t("한도 토큰 캐시 갱신", "Refresh limit token cache", "上限トークンキャッシュを更新", "Actualizar caché del token de límite", "Actualiser le cache du token de limite", "Atualizar cache do token de limite", "Limit-Token-Cache aktualisieren", "Обновить токен") }
    var onlyOnPress: String { t("누를 때만 Keychain을 읽어 한도를 갱신한다", "Reads Keychain only when pressed, to refresh limits", "押した時のみKeychainを読んで上限を更新します", "Solo lee Keychain al pulsar, para actualizar los límites", "Lit le Keychain uniquement sur appui, pour actualiser les limites", "Só lê o Keychain ao clicar, para atualizar os limites", "Liest Keychain nur auf Knopfdruck, um die Limits zu aktualisieren", "Читает Связку ключей только по нажатию, чтобы обновить лимиты") }
    var launchAtLogin: String { t("로그인 시 자동 시작", "Launch at login", "ログイン時に自動起動", "Iniciar al arrancar sesión", "Lancer à l'ouverture de session", "Abrir ao iniciar sessão", "Bei der Anmeldung starten", "Запускать при входе в систему") }
    var launchAtLoginApprovalHint: String {
        t("시스템 설정에서 PokeTokenBarV2를 허용해야 자동으로 시작한다.",
          "Allow PokeTokenBarV2 in System Settings to launch at login.",
          "ログイン時に起動するには、システム設定で PokeTokenBarV2 を許可してください。",
          "Permite PokeTokenBarV2 en Ajustes del Sistema para abrirlo al iniciar sesión.",
          "Autorisez PokeTokenBarV2 dans Réglages Système pour l’ouvrir à la connexion.",
          "Permita o PokeTokenBarV2 nos Ajustes do Sistema para abri-lo ao iniciar sessão.",
          "Erlaube PokeTokenBarV2 in den Systemeinstellungen, damit es bei der Anmeldung startet.",
          "Разрешите PokeTokenBarV2 в Системных настройках, чтобы запускать его при входе.")
    }
    var bundledOnly: String { t(".app 번들로 설치된 경우에만 사용 가능 (scripts/build-app.sh)", "Available only when installed as an .app bundle (scripts/build-app.sh)", ".appバンドルでインストールした場合のみ利用可能 (scripts/build-app.sh)", "Disponible solo si se instaló como paquete .app (scripts/build-app.sh)", "Disponible uniquement si installé comme paquet .app (scripts/build-app.sh)", "Disponível apenas quando instalado como pacote .app (scripts/build-app.sh)", "Nur verfügbar, wenn die App als .app-Bundle installiert ist (scripts/build-app.sh)", "Доступно только при установке в виде .app (scripts/build-app.sh)") }
    var notificationsSection: String { t("알림", "Notifications", "通知", "Notificaciones", "Notifications", "Notificações", "Benachrichtigungen", "Уведомления") }
    // MARK: claude.ai 세션 키 (Keychain 프롬프트 없는 한도 경로)
    var sessionKeyLabel: String { t("claude.ai 세션 키", "claude.ai session key", "claude.ai セッションキー", "Clave de sesión de claude.ai", "Clé de session claude.ai", "Chave de sessão do claude.ai", "claude.ai-Sitzungsschlüssel", "Ключ сессии claude.ai") }
    var sessionKeyHint: String {
        t("Keychain 팝업 없이 공식 한도를 조회한다. 브라우저 개발자 도구의 Application → Cookies → claude.ai에서 sessionKey 값을 복사해 붙여넣을 것.",
          "Fetches official limits with no Keychain pop-up. Paste the value from DevTools → Application → Cookies → claude.ai → sessionKey.",
          "Keychain のポップアップなしで公式上限を取得します。開発者ツール → Application → Cookies → claude.ai → sessionKey の値を貼り付けてください。",
          "Obtiene los límites oficiales sin avisos de Keychain. Pega el valor de DevTools → Application → Cookies → claude.ai → sessionKey.",
          "Récupère les limites officielles sans pop-up Keychain. Colle la valeur depuis DevTools → Application → Cookies → claude.ai → sessionKey.",
          "Busca os limites oficiais sem avisos do Keychain. Cole o valor de DevTools → Application → Cookies → claude.ai → sessionKey.",
          "Ruft offizielle Limits ohne Keychain-Pop-up ab. Füge den Wert aus DevTools → Application → Cookies → claude.ai → sessionKey ein.",
          "Загружает официальные лимиты без запросов Связки ключей. Вставьте значение из DevTools → Application → Cookies → claude.ai → sessionKey.")
    }
    var sessionKeyPerAccountNote: String {
        t("기본 Claude 계정(~/.claude)에 적용한다. 다른 계정의 키는 아래에 넣는다.",
          "Applies to the default Claude account (~/.claude). Each other account can have its own key below.",
          "デフォルトの Claude アカウント（~/.claude）に適用されます。ほかのアカウントは下でそれぞれキーを設定できます。",
          "Se aplica a la cuenta de Claude predeterminada (~/.claude). Cada una de las otras cuentas puede tener su propia clave abajo.",
          "Concerne le compte Claude principal (~/.claude). Chaque autre compte peut avoir sa propre clé ci-dessous.",
          "Aplica-se à conta padrão do Claude (~/.claude). Cada uma das outras contas pode ter a própria chave abaixo.",
          "Gilt für das Standard-Claude-Konto (~/.claude). Jedes weitere Konto kann unten einen eigenen Schlüssel haben.",
          "Действует для основного аккаунта Claude (~/.claude). Для остальных аккаунтов ниже можно задать отдельные ключи.")
    }
    /// An additional account's own key row: the account's tab title, or its folder before its limits load.
    func accountSessionKeyLabel(_ account: String) -> String {
        t("\(account) 세션 키", "Session key for \(account)", "\(account) のセッションキー",
          "Clave de sesión de \(account)", "Clé de session de \(account)", "Chave de sessão de \(account)",
          "Sitzungsschlüssel für \(account)",
          "Ключ сессии: \(account)")
    }
    /// 평문 보관을 숨기지 않는다 — 사용자가 무엇을 맡기는지, 어떻게 취소하는지 알아야 한다.
    var sessionKeyStorageNote: String {
        t("키는 이 Mac에 암호화 없이 저장되고 본인만 읽을 수 있다. 브라우저에서 로그아웃하면 무효가 된다.",
          "The key is stored unencrypted on this Mac and only you can read it. Logging out in your browser invalidates it.",
          "キーはこの Mac に暗号化なしで保存され、本人のみ読み取れます。ブラウザでログアウトすると無効になります。",
          "La clave se guarda sin cifrar en este Mac y solo tú puedes leerla. Al cerrar sesión en el navegador se invalida.",
          "La clé est enregistrée non chiffrée sur ce Mac, lisible par toi seul. Te déconnecter dans le navigateur l'invalide.",
          "A chave fica sem criptografia neste Mac e só você pode lê-la. Sair da conta no navegador a invalida.",
          "Der Schlüssel liegt unverschlüsselt auf diesem Mac und nur du kannst ihn lesen. Meldest du dich im Browser ab, wird er ungültig.",
          "Ключ хранится на этом Mac без шифрования и доступен только вам. Выход из аккаунта в браузере делает его недействительным.")
    }
    var sessionKeySaved: String { t("설정됨", "Saved", "設定済み", "Guardada", "Enregistrée", "Salva", "Gespeichert", "Сохранено") }
    var save: String { t("저장", "Save", "保存", "Guardar", "Enregistrer", "Salvar", "Speichern", "Сохранить") }
    var delete: String { t("삭제", "Delete", "削除", "Eliminar", "Supprimer", "Excluir", "Löschen", "Удалить") }
    var sessionKeyOrganizationLabel: String { t("조직", "Organization", "組織", "Organización", "Organisation", "Organização", "Organisation", "Организация") }
    var sessionKeyMalformedError: String {
        t("세션 키 형식이 아니다. sk-ant-로 시작하는 sessionKey 값 전체를 붙여넣을 것.",
          "That isn't a session key. Paste the whole sessionKey value (starts with sk-ant-).",
          "セッションキーの形式ではありません。sk-ant- で始まる sessionKey の値全体を貼り付けてください。",
          "Eso no es una clave de sesión. Pega todo el valor de sessionKey (empieza por sk-ant-).",
          "Ce n'est pas une clé de session. Colle toute la valeur de sessionKey (elle commence par sk-ant-).",
          "Isso não é uma chave de sessão. Cole todo o valor de sessionKey (começa com sk-ant-).",
          "Das ist kein Sitzungsschlüssel. Füge den vollständigen sessionKey-Wert ein (beginnt mit sk-ant-).",
          "Это не ключ сессии. Вставьте значение sessionKey целиком (начинается с sk-ant-).")
    }
    var sessionKeyExpiredError: String {
        t("세션 키가 만료됐다. 브라우저에서 다시 복사해 붙여넣을 것.",
          "The session key expired. Copy a fresh one from your browser and paste it again.",
          "セッションキーの有効期限が切れました。ブラウザから再度コピーして貼り付けてください。",
          "La clave de sesión caducó. Copia una nueva desde el navegador y pégala otra vez.",
          "La clé de session a expiré. Copie-en une nouvelle depuis le navigateur et colle-la à nouveau.",
          "A chave de sessão expirou. Copie uma nova do navegador e cole de novo.",
          "Der Sitzungsschlüssel ist abgelaufen. Kopiere einen neuen aus deinem Browser und füge ihn erneut ein.",
          "Срок действия ключа сессии истёк. Скопируйте новый из браузера и вставьте снова.")
    }
    var sessionKeyNoOrgError: String {
        t("이 키로 한도를 볼 수 있는 조직이 없다.",
          "No organization on this key can show limits.",
          "このキーで上限を確認できる組織がありません。",
          "Ninguna organización de esta clave puede mostrar límites.",
          "Aucune organisation liée à cette clé ne peut afficher de limites.",
          "Nenhuma organização desta chave pode mostrar limites.",
          "Keine Organisation dieses Schlüssels kann Limits anzeigen.",
          "Ни одна организация с этим ключом не может показать лимиты.")
    }

    // MARK: 세션 키 만료 안내 — OAuth 만료와 처방이 다르므로 문구·행동을 따로 둔다
    var sessionKeyExpiredTitle: String {
        t("claude.ai 세션 키가 만료됐다",
          "claude.ai session key expired",
          "claude.ai セッションキーの期限切れ",
          "La clave de sesión de claude.ai caducó",
          "Clé de session claude.ai expirée",
          "A chave de sessão do claude.ai expirou",
          "claude.ai-Sitzungsschlüssel abgelaufen",
          "Ключ сессии claude.ai истёк")
    }
    /// Keychain 재조회를 권하지 않는다 — 세션 키가 죽은 상태에서 그건 아무것도 고치지 못하고,
    /// 하필 세션 키로 피하려던 그 팝업을 띄운다.
    var sessionKeyExpiredNoticeHint: String {
        t("만료되기 전의 값이다. sessionKey를 다시 복사해 설정 → 고급에 붙여넣을 것.",
          "The numbers shown are from before it expired. Copy a fresh sessionKey and paste it under Settings → Advanced.",
          "表示中の値は期限切れ前のものです。sessionKey を再度コピーし、設定 → 詳細に貼り付けてください。",
          "Los valores mostrados son anteriores a la caducidad. Copia una nueva sessionKey y pégala en Ajustes → Avanzado.",
          "Les valeurs affichées datent d'avant l'expiration. Copie une nouvelle sessionKey et colle-la dans Réglages → Avancé.",
          "Os valores exibidos são de antes de expirar. Copie uma nova sessionKey e cole em Ajustes → Avançado.",
          "Die angezeigten Werte stammen von vor dem Ablauf. Kopiere einen neuen sessionKey und füge ihn unter Einstellungen → Erweitert ein.",
          "Показаны данные, полученные до истечения ключа. Скопируйте новый sessionKey и вставьте его в «Настройки → Дополнительно».")
    }
    var sessionKeyExpiredBadge: String {
        t("만료됨", "Expired", "期限切れ", "Caducada", "Expirée", "Expirada", "Abgelaufen", "Истёк")
    }

    // MARK: Claude Keychain 항상 허용 초기화 도움말 (상시 안내)
    var claudeKeychainHelpTitle: String {
        t("암호를 자주 묻는 이유",
          "Why does it ask for password periodically?",
          "なぜ定期的にパスワードを求められるのですか？",
          "¿Por qué pide la contraseña periódicamente?",
          "Pourquoi le mot de passe est-il demandé périodiquement ?",
          "Por que pede a senha periodicamente?",
          "Warum wird regelmäßig nach dem Passwort gefragt?",
          "Почему периодически запрашивается пароль?")
    }
    var claudeKeychainHelpBody: String {
        t("Claude CLI가 토큰을 바꾸면 Keychain 허용이 풀린다. 세션 키를 등록하면 암호를 묻지 않는다.",
          "When Claude CLI rotates tokens, macOS resets the Keychain permission. With a session key registered, no password is asked.",
          "Claude CLI がトークンをローテーションすると、Keychain の許可がリセットされます。セッションキーを登録すると、パスワードは求められません。",
          "Cuando Claude CLI rota tokens, macOS restablece el permiso del Llavero. Con una clave de sesión registrada no se pide contraseña.",
          "Lorsque Claude CLI renouvelle les jetons, macOS réinitialise l'autorisation du Keychain. Avec une clé de session enregistrée, aucun mot de passe n'est demandé.",
          "Quando o Claude CLI renova tokens, o macOS redefine a permissão do Keychain. Com uma chave de sessão cadastrada, a senha não é pedida.",
          "Wenn Claude CLI Tokens erneuert, setzt macOS die Keychain-Berechtigung zurück. Mit einem registrierten Sitzungsschlüssel wird kein Passwort abgefragt.",
          "Когда Claude CLI обновляет токены, macOS сбрасывает разрешение в Связке ключей. Если добавить ключ сессии, пароль не запрашивается.")
    }
    var registerSessionKey: String {
        t("세션 키 등록",
          "Register Session Key",
          "セッションキーを登録",
          "Registrar clave de sesión",
          "Enregistrer la clé de session",
          "Cadastrar chave de sessão",
          "Sitzungsschlüssel registrieren",
          "Добавить ключ сессии")
    }
    var claudeKeychainHelpTooltip: String {
        t("Claude 키체인 인증 안내",
          "Claude Keychain authentication info",
          "Claude Keychain 認証について",
          "Información de autenticación de Keychain de Claude",
          "Info sur l'authentification Keychain Claude",
          "Informações de autenticação do Keychain do Claude",
          "Claude Keychain-Authentifizierungsinformation",
          "Об авторизации Claude через Связку ключей")
    }

    var limitNotificationsLabel: String { t("한도 알림", "Limit alerts", "上限通知", "Alertas de límite", "Alertes de limite", "Alertas de limite", "Limit-Warnungen", "Оповещения о лимитах") }
    var companionNotificationsLabel: String { t("Companion 이벤트 (부화·진화)", "Companion events (hatch / evolve)", "コンパニオンイベント（孵化・進化）", "Eventos del compañero (eclosión / evolución)", "Événements du compagnon (éclosion / évolution)", "Eventos do companheiro (nascimento / evolução)", "Begleiter-Ereignisse (Schlüpfen / Entwicklung)", "События компаньона (вылупление / эволюция)") }
    var statusChecksLabel: String { t("프로바이더 상태 확인", "Provider status checks", "プロバイダー状態チェック", "Comprobación de estado de proveedores", "Vérification de l'état des fournisseurs", "Verificação de status dos provedores", "Anbieterstatus prüfen", "Проверка статуса провайдеров") }
    var statusChecksHint: String { t("Claude·OpenAI 장애를 팝오버에 표시 (알림 아님)", "Show Claude / OpenAI incidents in the popover (not a notification)", "Claude・OpenAIの障害をポップオーバーに表示（通知ではない）", "Muestra incidentes de Claude/OpenAI en el popover (no es una notificación)", "Affiche les incidents Claude / OpenAI dans le popover (pas une notification)", "Mostra incidentes do Claude/OpenAI no painel (não é uma notificação)", "Störungen bei Claude / OpenAI im Popover anzeigen (keine Benachrichtigung)", "Показывать инциденты Claude / OpenAI во всплывающем окне (не уведомлением)") }
    var warning: String { t("경고", "Warning", "警告", "Aviso", "Avertissement", "Aviso", "Warnung", "Предупреждение") }
    var critical: String { t("임박", "Critical", "切迫", "Crítico", "Critique", "Crítico", "Kritisch", "Критично") }
    var aggregationNote: String { t("토큰 집계 기준: totalTokens (input + output + cache, 로컬 날짜)", "Token basis: totalTokens (input + output + cache, local date)", "集計基準: totalTokens (input + output + cache, ローカル日付)", "Base de cálculo: totalTokens (input + output + cache, fecha local)", "Base de calcul : totalTokens (input + output + cache, date locale)", "Base de cálculo: totalTokens (input + output + cache, data local)", "Token-Grundlage: totalTokens (input + output + cache, lokales Datum)", "Подсчёт токенов: totalTokens (ввод + вывод + кэш, по местной дате)") }
    var trackedProvidersSectionTitle: String { t("추적할 프로바이더", "Tracked providers", "集計するプロバイダー", "Proveedores rastreados", "Fournisseurs suivis", "Provedores monitorados", "Erfasste Anbieter", "Отслеживаемые провайдеры") }
    var trackedProvidersHint: String {
        t("끈 프로바이더는 집계와 성장에서 빠진다.",
          "Turned-off providers are excluded from totals and Pokémon growth.",
          "オフにしたプロバイダーは集計とポケモンの成長から外れます。",
          "Los proveedores desactivados quedan fuera de los totales y del crecimiento del Pokémon.",
          "Les fournisseurs désactivés sont exclus des totaux et de la croissance du Pokémon.",
          "Provedores desativados ficam fora dos totais e do crescimento do Pokémon.",
          "Deaktivierte Anbieter fehlen in den Summen und beim Pokémon-Wachstum.",
          "Отключённые провайдеры не входят в итоги и рост покемона.")
    }
    var customScanProviderLabel: String { t("프로바이더", "Provider", "プロバイダー", "Proveedor", "Fournisseur", "Provedor", "Anbieter", "Провайдер") }
    var customScanRootsLabel: String { t("추가 스캔 폴더", "Additional scan folders", "追加スキャンフォルダ", "Carpetas de escaneo adicionales", "Dossiers d'analyse supplémentaires", "Pastas extras para escanear", "Zusätzliche Scan-Ordner", "Дополнительные папки для сканирования") }
    var customScanRootsHint: String {
        t("로그가 기본 위치에 없을 때만 넣는다. 쉼표나 줄바꿈으로 구분하고 *를 쓸 수 있다. 다른 프로바이더 폴더는 넣지 말 것.",
          "Only for this provider's logs outside the built-in locations. Comma/newline separated, * wildcards. Do not point at another provider's folder.",
          "選択したプロバイダーのログが既定の場所にないときだけ。カンマ・改行区切り、*ワイルドカード。別プロバイダーのフォルダは指定しないでください。",
          "Solo para los registros de este proveedor fuera de las ubicaciones integradas. Separados por coma o salto de línea; comodines *. No indiques la carpeta de otro proveedor.",
          "Uniquement pour les journaux de ce fournisseur en dehors des emplacements intégrés. Séparés par des virgules ou des retours à la ligne ; caractères génériques *. N'indique pas le dossier d'un autre fournisseur.",
          "Só para os logs deste provedor fora dos locais padrão. Separados por vírgula ou quebra de linha; curingas *. Não aponte para a pasta de outro provedor.",
          "Nur für Protokolle dieses Anbieters außerhalb der Standardpfade. Durch Kommas oder Zeilenumbrüche getrennt, * als Platzhalter. Wähle keinen Ordner eines anderen Anbieters.",
          "Только для логов этого провайдера вне стандартных мест. Через запятую или с новой строки, поддерживается подстановка *. Не указывайте папку другого провайдера.")
    }
    var customScanRootsPlaceholder: String { t("~/path/to/sessions", "~/path/to/sessions", "~/path/to/sessions", "~/path/to/sessions", "~/path/to/sessions", "~/path/to/sessions", "~/path/to/sessions", "~/path/to/sessions") }
    func customScanRootsMatches(_ n: Int) -> String {
        t("추가 폴더 \(n)개를 스캔했다", "Scans \(n) extra folder(s)", "\(n)個の追加フォルダをスキャン", "Escanea \(n) carpeta(s) extra", "Analyse \(n) dossier(s) supplémentaire(s)", "Escaneando \(n) pasta(s) extra", "Zusätzlich gescannte Ordner: \(n)", "Сканируется дополнительных папок: \(n)")
    }
    // MARK: Additional Claude accounts (Settings → Advanced)
    var additionalClaudeAccountsLabel: String { t("추가 Claude 계정", "Additional Claude accounts", "追加のClaudeアカウント", "Cuentas de Claude adicionales", "Comptes Claude supplémentaires", "Contas extras do Claude", "Weitere Claude-Konten", "Дополнительные аккаунты Claude") }
    var additionalClaudeAccountsHint: String {
        t("~/.claude-* 폴더와 CLAUDE_CONFIG_DIR은 자동으로 찾는다. 다른 위치의 폴더만 쉼표나 줄바꿈으로 구분해 추가할 것.",
          "~/.claude-* folders and CLAUDE_CONFIG_DIR are detected automatically. Add only folders stored elsewhere, comma/newline separated.",
          "~/.claude-* フォルダと CLAUDE_CONFIG_DIR は自動検出されます。別の場所のフォルダだけをカンマ・改行区切りで追加してください。",
          "Las carpetas ~/.claude-* y CLAUDE_CONFIG_DIR se detectan solos. Añade solo las carpetas guardadas en otro lugar, separadas por coma o salto de línea.",
          "Les dossiers ~/.claude-* et CLAUDE_CONFIG_DIR sont détectés automatiquement. Ajoute seulement les dossiers rangés ailleurs, séparés par des virgules ou des retours à la ligne.",
          "As pastas ~/.claude-* e CLAUDE_CONFIG_DIR são detectados automaticamente. Adicione só pastas guardadas em outro lugar, separadas por vírgula ou quebra de linha.",
          "~/.claude-*-Ordner und CLAUDE_CONFIG_DIR werden automatisch erkannt. Füge nur Ordner an anderen Orten hinzu, durch Kommas oder Zeilenumbrüche getrennt.",
          "Папки ~/.claude-* и CLAUDE_CONFIG_DIR находятся автоматически. Добавляйте только папки в других местах, через запятую или с новой строки.")
    }
    func additionalClaudeAccountsDetected(_ folders: String) -> String {
        t("자동 감지: \(folders)", "Detected: \(folders)", "自動検出: \(folders)", "Detectadas: \(folders)", "Détectés : \(folders)", "Detectadas: \(folders)", "Erkannt: \(folders)", "Найдено: \(folders)")
    }
    var trackedAccountLabel: String { t("추적할 Claude 계정", "Tracked Claude account", "追跡する Claude アカウント", "Cuenta de Claude seguida", "Compte Claude suivi", "Conta do Claude acompanhada", "Verfolgtes Claude-Konto", "Отслеживаемый аккаунт Claude") }
    func trackedAccountToolTip(_ title: String) -> String {
        t("추적할 Claude 계정: \(title)", "Tracked Claude account: \(title)", "追跡する Claude アカウント: \(title)",
          "Cuenta de Claude seguida: \(title)", "Compte Claude suivi : \(title)",
          "Conta do Claude acompanhada: \(title)", "Verfolgtes Claude-Konto: \(title)", "Отслеживаемый аккаунт Claude: \(title)")
    }
    var trackedAccountHint: String {
        t("메뉴 막대에 이 계정의 한도를 표시한다.",
          "Shows this account's limit in the menu bar.",
          "このアカウントの上限をメニューバーに表示します。",
          "Muestra el límite de esta cuenta en la barra de menús.",
          "Affiche la limite de ce compte dans la barre des menus.",
          "Mostra o limite desta conta na barra de menus.",
          "Zeigt das Limit dieses Kontos in der Menüleiste.",
          "Показывает лимит этого аккаунта в строке меню.")
    }
    var trackedAccountAutomatic: String { t("자동 (마지막 사용)", "Automatic (last used)", "自動（最後に使用）", "Automático (último usado)", "Automatique (dernier utilisé)", "Automático (último usado)", "Automatisch (zuletzt verwendet)", "Автоматически (последний активный)") }
    var trackedAccountHighest: String { t("사용률 최고", "Highest usage", "使用率が最大", "Mayor uso", "Le plus chargé", "Maior uso", "Höchste Auslastung", "Наибольший расход") }
    var additionalClaudeAccountsPlaceholder: String { t("~/.claude-work", "~/.claude-work", "~/.claude-work", "~/.claude-work", "~/.claude-work", "~/.claude-work", "~/.claude-work", "~/.claude-work") }
    func additionalClaudeAccountsFound(_ n: Int) -> String {
        t("계정 폴더 \(n)개 찾음", "\(n) account folder(s) found", "アカウントフォルダが\(n)個見つかりました", "\(n) carpeta(s) de cuenta encontrada(s)", "\(n) dossier(s) de compte trouvé(s)", "\(n) pasta(s) de conta encontrada(s)", "Gefundene Kontoordner: \(n)", "Найдено папок аккаунтов: \(n)")
    }
    var close: String { t("닫기", "Close", "閉じる", "Cerrar", "Fermer", "Fechar", "Schließen", "Закрыть") }

    // MARK: 세이브 이전 (설정 → 백업 & 이전)
    var transferSectionTitle: String { t("백업 & 이전", "Backup & Transfer", "バックアップと移行", "Copia de seguridad y transferencia", "Sauvegarde et transfert", "Backup e transferência", "Sicherung & Übertragung", "Резервная копия и перенос") }
    var exportSaveLabel: String { t("세이브 내보내기", "Export save", "セーブを書き出す", "Exportar partida", "Exporter la sauvegarde", "Exportar save", "Spielstand exportieren", "Экспорт сохранения") }
    var exportSaveHint: String {
        t("진행 상태를 파일로 저장한다",
          "Saves your progress to a file",
          "進行状況をファイルに保存します",
          "Guarda tu progreso en un archivo",
          "Enregistre ta progression dans un fichier",
          "Salva seu progresso em um arquivo",
          "Speichert deinen Fortschritt in einer Datei",
          "Сохраняет прогресс в файл")
    }
    var exportSaveButton: String { t("내보내기…", "Export…", "書き出す…", "Exportar…", "Exporter…", "Exportar…", "Exportieren…", "Экспортировать…") }
    var importSaveLabel: String { t("세이브 불러오기", "Import save", "セーブを読み込む", "Importar partida", "Importer une sauvegarde", "Importar save", "Spielstand importieren", "Импорт сохранения") }
    var importSaveHint: String {
        t("다른 Mac에서 내보낸 파일을 불러온다",
          "Loads a file exported from another Mac",
          "他のMacから書き出したファイルを読み込みます",
          "Carga un archivo exportado desde otro Mac",
          "Charge un fichier exporté depuis un autre Mac",
          "Carrega um arquivo exportado de outro Mac",
          "Lädt eine auf einem anderen Mac exportierte Datei",
          "Загружает файл, экспортированный на другом Mac")
    }
    var importSaveButton: String { t("불러오기…", "Import…", "読み込む…", "Importar…", "Importer…", "Importar…", "Importieren…", "Импортировать…") }
    var importConfirmTitle: String {
        t("이 Mac의 진행을 대체하겠습니까?", "Replace this Mac's progress?", "このMacの進行を置き換えますか？", "¿Reemplazar el progreso de este Mac?", "Remplacer la progression de ce Mac ?", "Substituir o progresso deste Mac?", "Fortschritt auf diesem Mac ersetzen?", "Заменить прогресс на этом Mac?")
    }
    /// 무엇이 사라지는지 수치로 적는다 — 일반적인 "정말 진행할까요?" 보다 판단에 실제로 쓸모 있다.
    /// 내보낸 시각·출처 기기를 함께 보여주는 이유: 도감 수가 같으면 3주 전 세이브도 문구가 똑같아,
    /// 오래된 파일을 되돌리는 상황을 사용자가 알아챌 단서가 없다.
    func importConfirmBody(incomingDex: Int, incomingTokens: String,
                           exportedAt: String, sourceDevice: String,
                           currentDex: Int, currentTokens: String) -> String {
        t("""
          불러올 세이브: 도감 \(incomingDex)마리 · 누적 \(incomingTokens)
          내보낸 시각: \(exportedAt) · \(sourceDevice)
          현재 이 Mac: 도감 \(currentDex)마리 · 누적 \(currentTokens)

          이 Mac의 진행은 대체된다. 직전 상태는 백업으로 남는다. (최근 5개)
          """,
          """
          Incoming save: \(incomingDex) in Pokédex · \(incomingTokens) lifetime
          Exported: \(exportedAt) · \(sourceDevice)
          This Mac now: \(currentDex) in Pokédex · \(currentTokens) lifetime

          This Mac's progress is replaced. The previous state is kept as a backup (last 5).
          """,
          """
          読み込むセーブ: 図鑑 \(incomingDex)匹 · 累計 \(incomingTokens)
          書き出し日時: \(exportedAt) · \(sourceDevice)
          現在のこのMac: 図鑑 \(currentDex)匹 · 累計 \(currentTokens)

          このMacの進行は置き換えられます。直前の状態はバックアップとして残ります（最新5件）。
          """,
          """
          Partida a importar: Pokédex \(incomingDex) · \(incomingTokens) acumulados
          Exportada: \(exportedAt) · \(sourceDevice)
          Este Mac ahora: Pokédex \(currentDex) · \(currentTokens) acumulados

          El progreso de este Mac será reemplazado. El estado anterior se guarda como copia de seguridad (últimas 5).
          """,
          """
          Sauvegarde à importer : Pokédex \(incomingDex) · \(incomingTokens) cumulés
          Exportée : \(exportedAt) · \(sourceDevice)
          Ce Mac actuellement : Pokédex \(currentDex) · \(currentTokens) cumulés

          La progression de ce Mac sera remplacée. L'état précédent est conservé en sauvegarde (5 derniers).
          """,
          """
          Save a ser importado: Pokédex \(incomingDex) · \(incomingTokens) acumulados
          Exportado: \(exportedAt) · \(sourceDevice)
          Este Mac agora: Pokédex \(currentDex) · \(currentTokens) acumulados

          O progresso deste Mac será substituído. O estado anterior fica guardado como backup (últimos 5).
          """,
          """
          Zu importierender Spielstand: \(incomingDex) im Pokédex · \(incomingTokens) insgesamt
          Exportiert: \(exportedAt) · \(sourceDevice)
          Dieser Mac jetzt: \(currentDex) im Pokédex · \(currentTokens) insgesamt

          Der Fortschritt auf diesem Mac wird ersetzt. Der vorherige Stand bleibt als Sicherung erhalten (die letzten 5).
          """,
          """
          Импортируемое сохранение: Покедекс \(incomingDex) · \(incomingTokens) за всё время
          Экспортировано: \(exportedAt) · \(sourceDevice)
          Сейчас на этом Mac: Покедекс \(currentDex) · \(currentTokens) за всё время

          Прогресс на этом Mac будет заменён. Предыдущее состояние останется резервной копией (последние 5).
          """)
    }
    var importConfirmReplace: String { t("대체", "Replace", "置き換える", "Reemplazar", "Remplacer", "Substituir", "Ersetzen", "Заменить") }
    func importSaveDone(dex: Int, tokens: String) -> String {
        t("불러왔다 (도감 \(dex)마리, 누적 \(tokens))",
          "Imported (\(dex) in Pokédex, \(tokens) lifetime)",
          "読み込みました（図鑑 \(dex)匹、累計 \(tokens)）",
          "Importado (Pokédex \(dex), \(tokens) acumulados)",
          "Importé (Pokédex \(dex), \(tokens) cumulés)",
          "Importado (Pokédex \(dex), \(tokens) acumulados)",
          "Importiert (\(dex) im Pokédex, \(tokens) insgesamt)",
          "Импортировано (Покедекс \(dex), \(tokens) за всё время)")
    }

    // MARK: 스냅샷 백업 (설정 → 자동 백업)
    var snapshotsSectionTitle: String {
        t("자동 백업 (스냅샷)",
          "Automatic Backups (Snapshots)",
          "自動バックアップ（スナップショット）",
          "Copias automáticas (Instantáneas)",
          "Sauvegardes automatiques (Instantanés)",
          "Backups automáticos (Instantâneos)",
          "Automatische Sicherungen (Snapshots)",
          "Автоматические резервные копии (снимки)")
    }
    var createSnapshotButton: String {
        t("스냅샷 만들기",
          "Create snapshot",
          "スナップショットを作成",
          "Crear instantánea",
          "Créer un instantané",
          "Criar instantâneo",
          "Snapshot erstellen",
          "Создать снимок")
    }
    func snapshotHistoryState(expanded: Bool) -> String {
        expanded
            ? t("펼쳐짐", "Expanded", "展開", "Expandido", "Développé", "Expandido", "Erweitert", "Развёрнуто")
            : t("접힘", "Collapsed", "折りたたみ", "Contraído", "Réduit", "Recolhido", "Eingeklappt", "Свёрнуто")
    }
    var createSnapshotHint: String {
        t("지금 상태를 저장한다 (최근 10개)",
          "Saves your current progress (keeps up to 10)",
          "現在の進行状況を保存します（最新10件を保持）",
          "Guarda tu progreso actual (mantiene hasta 10)",
          "Enregistre ta progression actuelle (10 au maximum)",
          "Salva seu progresso atual (mantém até 10)",
          "Speichert deinen aktuellen Fortschritt (behält bis zu 10)",
          "Сохраняет текущий прогресс (хранится до 10)")
    }
    var snapshotCreatedToast: String {
        t("스냅샷을 저장했다",
          "Snapshot created",
          "スナップショットを作成しました",
          "Instantánea creada",
          "Instantané créé",
          "Instantâneo criado",
          "Snapshot erstellt",
          "Снимок создан")
    }
    var restoreSnapshotButton: String {
        t("복원",
          "Restore",
          "復元",
          "Restaurar",
          "Restaurer",
          "Restaurar",
          "Wiederherstellen",
          "Восстановить")
    }
    var restoreConfirmTitle: String {
        t("이 스냅샷으로 복원하겠습니까?",
          "Restore this snapshot?",
          "このスナップショットに復元しますか？",
          "¿Restaurar esta instantánea?",
          "Restaurer cet instantané ?",
          "Restaurar este instantâneo?",
          "Diesen Snapshot wiederherstellen?",
          "Восстановить этот снимок?")
    }
    func restoreConfirmBody(snapshotDate: String, snapshotDex: Int, snapshotTokens: String,
                            currentDex: Int, currentTokens: String) -> String {
        t("""
          복원할 스냅샷: 도감 \(snapshotDex)마리 · 누적 \(snapshotTokens)
          저장 시각: \(snapshotDate)
          현재 상태: 도감 \(currentDex)마리 · 누적 \(currentTokens)

          현재 상태는 새 스냅샷으로 저장한다.
          """,
          """
          Target snapshot: \(snapshotDex) in Pokédex · \(snapshotTokens) lifetime
          Created: \(snapshotDate)
          Current state: \(currentDex) in Pokédex · \(currentTokens) lifetime

          Your current state is saved as a new snapshot.
          """,
          """
          復元するスナップショット: 図鑑 \(snapshotDex)匹 · 累計 \(snapshotTokens)
          作成日時: \(snapshotDate)
          現在の状態: 図鑑 \(currentDex)匹 · 累計 \(currentTokens)

          現在の状態は新しいスナップショットとして保存されます。
          """,
          """
          Instantánea a restaurar: Pokédex \(snapshotDex) · \(snapshotTokens) acumulados
          Creada: \(snapshotDate)
          Estado actual: Pokédex \(currentDex) · \(currentTokens) acumulados

          Tu estado actual se guarda como una nueva instantánea.
          """,
          """
          Instantané à restaurer : Pokédex \(snapshotDex) · \(snapshotTokens) cumulés
          Créé le : \(snapshotDate)
          État actuel : Pokédex \(currentDex) · \(currentTokens) cumulés

          Ton état actuel est enregistré dans un nouvel instantané.
          """,
          """
          Instantâneo a restaurar: Pokédex \(snapshotDex) · \(snapshotTokens) acumulados
          Criado: \(snapshotDate)
          Estado atual: Pokédex \(currentDex) · \(currentTokens) acumulados

          Seu estado atual é salvo como um novo instantâneo.
          """,
          """
          Wiederherzustellender Snapshot: \(snapshotDex) im Pokédex · \(snapshotTokens) insgesamt
          Erstellt: \(snapshotDate)
          Aktueller Stand: \(currentDex) im Pokédex · \(currentTokens) insgesamt

          Dein aktueller Stand wird als neuer Snapshot gesichert.
          """,
          """
          Выбранный снимок: Покедекс \(snapshotDex) · \(snapshotTokens) за всё время
          Создан: \(snapshotDate)
          Текущее состояние: Покедекс \(currentDex) · \(currentTokens) за всё время

          Текущее состояние сохраняется как новый снимок.
          """)
    }
    func restoreDoneMessage(dex: Int, tokens: String) -> String {
        t("복원했다 (도감 \(dex)마리, 누적 \(tokens))",
          "Restored (\(dex) in Pokédex, \(tokens) lifetime)",
          "復元しました（図鑑 \(dex)匹、累計 \(tokens)）",
          "Restaurado (Pokédex \(dex), \(tokens) acumulados)",
          "Restauré (Pokédex \(dex), \(tokens) cumulés)",
          "Restaurado (Pokédex \(dex), \(tokens) acumulados)",
          "Wiederhergestellt (\(dex) im Pokédex, \(tokens) insgesamt)",
          "Восстановлено (Покедекс \(dex), \(tokens) за всё время)")
    }
    var noSnapshotsYet: String {
        t("저장된 스냅샷이 없다",
          "No snapshots saved",
          "保存されたスナップショットはありません",
          "No hay instantáneas guardadas",
          "Aucun instantané enregistré",
          "Nenhum instantâneo salvo",
          "Keine Snapshots gespeichert",
          "Снимков нет")
    }
    func snapshotDexAndTokens(dex: Int, tokens: String) -> String {
        t("도감 \(dex)마리 · 누적 \(tokens)",
          "Pokédex \(dex) · \(tokens) lifetime",
          "図鑑 \(dex)匹 · 累計 \(tokens)",
          "Pokédex \(dex) · \(tokens) acumulados",
          "Pokédex \(dex) · \(tokens) cumulés",
          "Pokédex \(dex) · \(tokens) acumulados",
          "Pokédex \(dex) · \(tokens) insgesamt",
          "Покедекс \(dex) · \(tokens) за всё время")
    }
    var importErrorNotSaveFile: String {
        t("PokeTokenBar 세이브 파일이 아니다.",
          "That isn't a PokeTokenBar save file.",
          "PokeTokenBar のセーブファイルではありません。",
          "Ese no es un archivo de partida de PokeTokenBar.",
          "Ce n'est pas un fichier de sauvegarde PokeTokenBar.",
          "Esse não é um arquivo de save do PokeTokenBar.",
          "Das ist keine PokeTokenBar-Spielstandsdatei.",
          "Это не файл сохранения PokeTokenBar.")
    }
    var importErrorNewerSchema: String {
        t("새 버전에서 만든 파일이다. 앱을 업데이트할 것.",
          "This save was made by a newer version. Update the app.",
          "より新しいバージョンで作成されたセーブです。アプリを更新してください。",
          "Esta partida se creó con una versión más reciente. Actualiza la app.",
          "Cette sauvegarde a été créée par une version plus récente. Mets l'app à jour.",
          "Esse save foi criado por uma versão mais recente. Atualize o app.",
          "Dieser Spielstand wurde mit einer neueren Version erstellt. Aktualisiere die App.",
          "Сохранение создано более новой версией. Обновите приложение.")
    }
    /// 불러오기 실패 사유 → 사용자 문구. 뷰가 아니라 여기 두는 이유는 이 매핑이 테스트 가능해야 하기
    /// 때문이다 — 매핑이 어긋나면 `SaveTransferError` 는 LocalizedError 가 아니라서 "The operation
    /// couldn't be completed…" 같은 원문이 그대로 노출된다(조용한 품질 저하).
    func importErrorMessage(_ error: Error) -> String {
        switch error {
        case SaveTransferError.notASaveFile:  return importErrorNotSaveFile
        case SaveTransferError.newerSchema:   return importErrorNewerSchema
        case SaveTransferError.fileTooLarge:  return importErrorTooLarge
        case SaveTransferError.backupFailed:  return importErrorBackupFailed
        default: return userFacingError(error)
        }
    }
    var importErrorTooLarge: String {
        t("파일이 너무 크다. 세이브 파일이 아니다.",
          "That file is too large. It isn't a save file.",
          "ファイルが大きすぎます。セーブファイルではありません。",
          "Ese archivo es demasiado grande. No es una partida.",
          "Ce fichier est trop volumineux. Ce n'est pas une sauvegarde.",
          "Esse arquivo é grande demais. Não é um save.",
          "Diese Datei ist zu groß. Sie ist kein Spielstand.",
          "Файл слишком большой. Это не файл сохранения.")
    }
    /// 백업을 못 남기면 불러오기를 중단한다 — 되돌릴 수단 없이 진행을 대체하지 않기 위해서다.
    var importErrorBackupFailed: String {
        t("백업에 실패해 불러오지 않았다. 저장 공간을 확인할 것.",
          "Not imported because the backup failed. Check free disk space.",
          "バックアップに失敗したため読み込みませんでした。ディスクの空き容量を確認してください。",
          "No se importó porque falló la copia de seguridad. Comprueba el espacio libre en disco.",
          "Import non effectué car la sauvegarde a échoué. Vérifie l'espace disque disponible.",
          "Não foi importado porque o backup falhou. Verifique o espaço livre em disco.",
          "Nicht importiert, weil die Sicherung fehlgeschlagen ist. Prüfe den freien Speicherplatz.",
          "Импорт не выполнен: не удалось сделать резервную копию. Проверьте свободное место на диске.")
    }

    // MARK: 문제점 알리기 (설정 → 메일 리포트)
    var reportProblem: String { t("문제점 알리기", "Report a problem", "問題を報告", "Reportar un problema", "Signaler un problème", "Relatar um problema", "Problem melden", "Сообщить о сбое") }
    var showLogFile: String { t("로그 파일 보기", "Show log file", "ログファイルを表示", "Mostrar archivo de registro", "Afficher le fichier journal", "Mostrar arquivo de log", "Protokolldatei anzeigen", "Показать файл журнала") }
    var reportAttachHint: String {
        t("GitHub 이슈 작성 화면을 연다. 이슈는 누구나 볼 수 있다.",
          "Opens a new GitHub issue. Anyone can read issues.",
          "GitHub の Issue 作成画面を開きます。Issue は誰でも閲覧できます。",
          "Abre una nueva incidencia en GitHub. Cualquiera puede leer las incidencias.",
          "Ouvre un nouveau ticket GitHub. Les tickets sont visibles par tous.",
          "Abre uma nova issue no GitHub. Qualquer pessoa pode ler as issues.",
          "Öffnet ein neues GitHub-Issue. Issues kann jeder lesen.",
          "Открывает форму новой задачи на GitHub. Задачи видны всем.")
    }
    func reportFallback(_ address: String) -> String {
        t("브라우저를 열 수 없다. 이슈 주소: \(address)",
          "Couldn't open the browser. Issue address: \(address)",
          "ブラウザを開けません。Issue のアドレス: \(address)",
          "No se pudo abrir el navegador. Dirección de la incidencia: \(address)",
          "Impossible d'ouvrir le navigateur. Adresse du ticket : \(address)",
          "Não foi possível abrir o navegador. Endereço da issue: \(address)",
          "Der Browser konnte nicht geöffnet werden. Issue-Adresse: \(address)",
          "Не удалось открыть браузер. Адрес задачи: \(address)")
    }
    func reportMailSubject(_ version: String) -> String {
        t("[PokeTokenBarV2] 문제 리포트 (v\(version))",
          "[PokeTokenBarV2] Problem report (v\(version))",
          "[PokeTokenBarV2] 問題レポート (v\(version))",
          "[PokeTokenBarV2] Reporte de problema (v\(version))",
          "[PokeTokenBarV2] Rapport de problème (v\(version))",
          "[PokeTokenBarV2] Relato de problema (v\(version))",
          "[PokeTokenBarV2] Problembericht (v\(version))",
          "[PokeTokenBarV2] Сообщение о проблеме (v\(version))")
    }
    func reportMailBody(version: String, os: String) -> String {
        t("""
        문제 내용:
        (언제, 어떤 화면에서, 어떻게 됐는지 적을 것)


        ---
        앱 버전: v\(version)
        macOS: \(os)
        로그 파일(개인 정보가 없는지 확인하고 첨부): ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        What happened:
        (Describe when, on which screen, and what you saw)


        ---
        App version: v\(version)
        macOS: \(os)
        Log file (check it for personal information, then attach): ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        問題の内容:
        （いつ・どの画面で・どうなったかをご記入ください）


        ---
        アプリのバージョン: v\(version)
        macOS: \(os)
        ログファイル（個人情報がないか確認して添付）: ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        Descripción del problema:
        (Describe cuándo, en qué pantalla y qué viste)


        ---
        Versión de la app: v\(version)
        macOS: \(os)
        Archivo de registro (revisa que no tenga datos personales y adjúntalo): ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        Ce qui s'est passé :
        (Décris quand, sur quel écran, et ce que tu as vu)


        ---
        Version de l'app : v\(version)
        macOS: \(os)
        Fichier journal (vérifie qu'il ne contient pas de données personnelles, puis joins-le) : ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        Descrição do problema:
        (Descreva quando, em qual tela e o que você viu)


        ---
        Versão do app: v\(version)
        macOS: \(os)
        Arquivo de log (confira se não há dados pessoais e anexe): ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        Was ist passiert:
        (Beschreibe, wann, auf welchem Bildschirm und was du gesehen hast)


        ---
        App-Version: v\(version)
        macOS: \(os)
        Protokolldatei (auf persönliche Daten prüfen, dann anhängen): ~/Library/Logs/PokeTokenBarV2.log
        """,
        """
        Что произошло:
        (Опишите, когда, на каком экране и что вы увидели)


        ---
        Версия приложения: v\(version)
        macOS: \(os)
        Файл журнала (проверьте, нет ли личных данных, и приложите): ~/Library/Logs/PokeTokenBarV2.log
        """)
    }

    /// 새로고침 간격 라벨 (초 단위 값 → 표시). 0 = 수동.
    func intervalLabel(_ seconds: TimeInterval) -> String {
        if seconds == 0 { return t("수동", "Manual", "手動", "Manual", "Manuel", "Manual", "Manuell", "Вручную") }
        let m = Int(seconds / 60)
        return t("\(m)분", "\(m) min", "\(m)分", "\(m) min", "\(m) min", "\(m) min", "\(m) Min.", "\(m) мин")
    }

    // MARK: 컴패니언
    var unknownNextEvolution: String { t("알 수 없는 다음 진화", "Unknown next evolution", "次の進化先は不明", "Próxima evolución desconocida", "Prochaine évolution inconnue", "Próxima evolução desconhecida", "Nächste Entwicklung unbekannt", "Следующая эволюция неизвестна") }
    var eggIncubating: String { t("🥚 부화 준비 중", "🥚 Incubating", "🥚 孵化の準備中", "🥚 Incubando", "🥚 En incubation", "🥚 Incubando", "🥚 Wird ausgebrütet", "🥚 Инкубация") }
    func eggToHatch(_ amount: String) -> String { t("부화까지 \(amount)", "\(amount) to hatch", "孵化まで \(amount)", "\(amount) para eclosionar", "\(amount) avant l'éclosion", "\(amount) para chocar", "\(amount) bis zum Schlüpfen", "Ещё \(amount) до вылупления") }
    /// 알 부화 임계 도달 후 외부 데이터 요청이 실패한 동안의 다음 새로고침 안내.
    var eggHatchDelayed: String {
        t("⏳ 부화가 늦어지고 있다",
          "⏳ Hatching is delayed",
          "⏳ 孵化が遅れています",
          "⏳ La eclosión se retrasa",
          "⏳ L’éclosion est retardée",
          "⏳ A eclosão está atrasada",
          "⏳ Das Schlüpfen verzögert sich",
          "⏳ Вылупление задерживается")
    }
    func toLevelEvolution(_ level: Int, _ amount: String) -> String {
        t("Lv.\(level) 진화까지 \(amount)", "\(amount) to Lv.\(level) evolution", "Lv.\(level) 進化まで \(amount)",
          "\(amount) para evolucionar en el nivel \(level)", "\(amount) avant l'évolution au niv. \(level)",
          "\(amount) para evoluir no nível \(level)", "\(amount) bis zur Entwicklung auf Lv. \(level)",
          "\(amount) до эволюции на ур. \(level)")
    }
    func toMaxLevel(_ amount: String) -> String {
        t("Lv.100까지 \(amount)", "\(amount) to Lv.100", "Lv.100まで \(amount)", "\(amount) para el nivel 100",
          "\(amount) avant le niv. 100", "\(amount) para o nível 100", "\(amount) bis Lv. 100", "\(amount) до ур. 100")
    }
    var fullyGrown: String { t("다 자랐다", "Fully grown", "成長しきりました", "Totalmente crecido", "Pleinement développé", "Totalmente crescido", "Ausgewachsen", "Полностью вырос") }
    func growthBoost(_ multiplier: Int) -> String { t("\(multiplier)× 성장", "\(multiplier)× growth", "成長 \(multiplier)倍", "Crecimiento ×\(multiplier)", "Croissance ×\(multiplier)", "Crescimento ×\(multiplier)", "\(multiplier)× Wachstum", "Рост ×\(multiplier)") }
    var dexEmptyTitle: String { t("아직 잡은 포켓몬이 없다!", "No Pokémon caught yet!", "まだ捕まえたポケモンがいません！", "¡Todavía no has capturado ningún Pokémon!", "Aucun Pokémon capturé pour l'instant !", "Você ainda não capturou nenhum Pokémon!", "Du hast noch kein Pokémon gefangen!", "Пока ни одного покемона!") }
    var dexEmptyHint: String { t("알이 부화하면 도감에 등록된다.", "A Pokémon is added to the Pokédex when its egg hatches.", "タマゴが孵化すると図鑑に登録されます。", "El Pokémon se registra en la Pokédex cuando su huevo eclosiona.", "Le Pokémon est ajouté au Pokédex quand son œuf éclot.", "O Pokémon é registrado na Pokédex quando o ovo choca.", "Schlüpft ein Ei, wird das Pokémon im Pokédex registriert.", "Когда яйцо вылупляется, покемон попадает в Покедекс.") }

    // MARK: 도감 요약 헤더
    var dexTitle: String { t("도감", "Pokédex", "図鑑", "Pokédex", "Pokédex", "Pokédex", "Pokédex", "Покедекс") }
    func dexMissingLabel(_ n: Int) -> String { t("#\(n), 미보유", "#\(n), Not owned", "#\(n)、未所持", "#\(n), No obtenido", "#\(n), non possédé", "#\(n), não obtido", "#\(n), nicht im Besitz", "#\(n), не получен") }
    func formsCollected(_ count: Int, of total: Int) -> String {
        t("폼 \(count)/\(total)", "Forms \(count)/\(total)", "フォルム \(count)/\(total)",
          "Formas \(count)/\(total)", "Formes \(count)/\(total)", "Formas \(count)/\(total)",
          "Formen \(count)/\(total)",
          "Формы: \(count)/\(total)")
    }
    var chooseForm: String {
        t("폼 선택", "Choose form", "フォルムを選択", "Elegir forma", "Choisir une forme", "Escolher forma", "Form auswählen", "Выбрать форму")
    }
    /// Usual look of a species whose official data names no form (Castform, Rotom, Kyurem, Genesect).
    var normalForm: String {
        t("노말폼", "Normal Form", "ノーマルフォルム", "Forma Normal", "Forme Normale", "Forma Normal", "Normalform", "Обычная форма")
    }
    var defaultFormDataNote: String {
        t("정보는 기본 폼 기준", "Data uses the default form", "データは基本フォルムに基づきます",
          "Datos de la forma predeterminada", "Données de la forme par défaut", "Dados da forma padrão",
          "Daten der Standardform", "Данные обычной формы")
    }
    var formNotCollected: String {
        t("미수집", "Not collected", "未収集", "Sin conseguir", "Non collectionnée", "Não coletada", "Noch nicht gesammelt", "Не собрано")
    }
    func dexPageLabel(_ page: Int, _ total: Int) -> String {
        t("\(total)페이지 중 \(page)페이지", "Page \(page) of \(total)", "\(total)ページ中 \(page)ページ", "Página \(page) de \(total)", "Page \(page) sur \(total)", "Página \(page) de \(total)", "Seite \(page) von \(total)", "Страница \(page) из \(total)")
    }
    var dexPagePrev: String { t("이전 페이지", "Previous page", "前のページ", "Página anterior", "Page précédente", "Página anterior", "Vorherige Seite", "Предыдущая страница") }
    var dexPageNext: String { t("다음 페이지", "Next page", "次のページ", "Página siguiente", "Page suivante", "Próxima página", "Nächste Seite", "Следующая страница") }
    var dexRaising: String { t("키우는 중", "Raising", "育成中", "Criando", "En élevage", "Treinando", "In Aufzucht", "Растёт") }
    var dexOwnershipAll: String { t("전체", "All", "すべて", "Todos", "Tous", "Todos", "Alle", "Все") }
    var dexOwnershipOwned: String { t("보유", "Owned", "所持", "Obtenidos", "Possédés", "Obtidos", "Im Besitz", "Есть") }
    var dexOwnershipMissing: String { t("미보유", "Not owned", "未所持", "No obtenido", "Non possédé", "Não obtido", "Nicht im Besitz", "Не получен") }
    var dexAllTypes: String { t("전체 타입", "All types", "すべてのタイプ", "Todos los tipos", "Tous les types", "Todos os tipos", "Alle Typen", "Все типы") }
    var dexTypeFilter: String { t("타입 필터", "Type filter", "タイプで絞り込み", "Filtro de tipo", "Filtre par type", "Filtro de tipo", "Typfilter", "Фильтр по типу") }
    /// 스프라이트 클릭 → 그 종의 도감 상세. 툴팁·접근성 라벨 공용.
    var dexOpenEntryHint: String { t("도감에서 보기", "View in Pokédex", "図鑑で見る", "Ver en la Pokédex", "Voir dans le Pokédex", "Ver na Pokédex", "Im Pokédex ansehen", "Открыть в Покедексе") }
    /// 도감 칸의 ✨ 를 읽어주는 명사 — 이모지는 스크린리더가 일관되게 읽지 못한다.
    var dexShinyLabel: String { t("이로치", "Shiny", "色違い", "Variocolor", "Chromatique", "Shiny", "Schillernd", "Шайни") }
    var dexSearchPlaceholder: String { t("이름 또는 #번호 검색…", "Search name or #…", "名前または#番号で検索…", "Buscar por nombre o #…", "Rechercher par nom ou #…", "Buscar por nome ou #…", "Nach Name oder # suchen…", "Поиск по имени или №…") }
    var sortTitle: String { t("정렬", "Sort", "並び替え", "Ordenar", "Trier", "Ordenar", "Sortieren", "Сортировка") }
    var sortDexNumberAsc: String { t("도감 번호 (낮은 순)", "Number (Low to High)", "図鑑番号（昇順）", "Nº de Pokédex (asc.)", "N° de Pokédex (croissant)", "Nº da Pokédex (crescente)", "Nummer (aufsteigend)", "Номер (по возрастанию)") }
    var sortDexNumberDesc: String { t("도감 번호 (높은 순)", "Number (High to Low)", "図鑑番号（降順）", "Nº de Pokédex (desc.)", "N° de Pokédex (décroissant)", "Nº da Pokédex (decrescente)", "Nummer (absteigend)", "Номер (по убыванию)") }
    var sortNameAsc: String { t("이름 (가나다·A-Z)", "Name (A–Z)", "名前（五十音・A-Z）", "Nombre (A–Z)", "Nom (A–Z)", "Nome (A–Z)", "Name (A–Z)", "Имя (A–Z)") }
    var sortNameDesc: String { t("이름 (역순)", "Name (Z–A)", "名前（逆順）", "Nombre (Z–A)", "Nom (Z–A)", "Nome (Z–A)", "Name (Z–A)", "Имя (Z–A)") }
    var filterShinyOnly: String { t("이로치만", "Shiny only", "色違いのみ", "Solo variocolor", "Chromatique uniquement", "Apenas Shiny", "Nur schillernde", "Только шайни") }
    var noSearchResults: String { t("검색 결과가 없다", "No Pokémon found", "見つかりませんでした", "No se encontraron Pokémon", "Aucun Pokémon trouvé", "Nenhum Pokémon encontrado", "Keine Pokémon gefunden", "Покемоны не найдены") }
    var clearFilters: String { t("필터 초기화", "Reset filters", "フィルターを解除", "Restablecer filtros", "Réinitialiser les filtres", "Redefinir filtros", "Filter zurücksetzen", "Сбросить фильтры") }
    func label(for option: CompanionStore.DexSortOption) -> String {
        switch option {
        case .numberAsc: return sortDexNumberAsc
        case .numberDesc: return sortDexNumberDesc
        case .nameAsc: return sortNameAsc
        case .nameDesc: return sortNameDesc
        }
    }
    var dexNormalLabel: String { t("일반", "Normal", "通常", "Normal", "Normal", "Normal", "Normal", "Обычный") }
    var dexAppearance: String { t("모습", "Appearance", "姿", "Aspecto", "Apparence", "Aparência", "Aussehen", "Внешний вид") }
    var dexAppearancePreview: String { t("수집한 모습 · 종 정보", "Collected appearance · species reference", "収集した姿・種情報", "Aspecto coleccionado · datos de especie", "Apparence collectionnée · données de l’espèce", "Aparência coletada · dados da espécie", "Gesammeltes Aussehen · Speziesdaten", "Собранный облик · образец вида") }
    // MARK: Pokémon 상세
    var loadingPokemonDetails: String { t("포켓몬 정보를 불러오는 중…", "Loading Pokémon details…", "ポケモン情報を読み込み中…", "Cargando detalles del Pokémon…", "Chargement des détails du Pokémon…", "Carregando detalhes do Pokémon…", "Pokémon-Details werden geladen…", "Загрузка данных покемона…") }
    var pokemonDetailsUnavailable: String { t("포켓몬 정보를 불러오지 못했다.", "Pokémon details could not be loaded.", "ポケモン情報を読み込めませんでした。", "No se pudieron cargar los detalles.", "Impossible de charger les détails.", "Não foi possível carregar os detalhes.", "Pokémon-Details konnten nicht geladen werden.", "Не удалось загрузить данные покемона.") }
    var pokemonIndividual: String { t("개체", "Individual", "個体", "Ejemplar", "Individu", "Indivíduo", "Individuum", "Особь") }
    var level: String { t("레벨", "Level", "レベル", "Nivel", "Niveau", "Nível", "Level", "Уровень") }
    var gender: String { t("성별", "Gender", "性別", "Sexo", "Sexe", "Gênero", "Geschlecht", "Пол") }
    var nature: String { t("성격", "Nature", "性格", "Naturaleza", "Nature", "Natureza", "Wesen", "Характер") }
    var ability: String { t("특성", "Ability", "特性", "Habilidad", "Talent", "Habilidade", "Fähigkeit", "Способность") }
    var hiddenAbility: String { t("숨겨진 특성", "Hidden Ability", "隠れ特性", "Habilidad oculta", "Talent caché", "Habilidade oculta", "Versteckte Fähigkeit", "Скрытая способность") }
    var hidden: String { t("숨김", "Hidden", "隠れ", "Oculta", "Caché", "Oculta", "Versteckt", "Скрытая") }
    var actualStats: String { t("실제 능력치", "Actual stats", "実能力値", "Estadísticas reales", "Stats réelles", "Atributos reais", "Tatsächliche Werte", "Фактические характеристики") }
    var baseStats: String { t("기본 능력치", "Base stats", "種族値", "Estadísticas base", "Stats de base", "Atributos base", "Basiswerte", "Базовые характеристики") }
    var speciesData: String { t("종 정보", "Species data", "種情報", "Datos de especie", "Données de l’espèce", "Dados da espécie", "Speziesdaten", "Данные вида") }
    var height: String { t("키", "Height", "高さ", "Altura", "Taille", "Altura", "Größe", "Рост") }
    var weight: String { t("몸무게", "Weight", "重さ", "Peso", "Poids", "Peso", "Gewicht", "Вес") }
    var baseStatTotal: String { t("합계", "Base total", "合計", "Total base", "Total de base", "Total base", "Basiswertsumme", "Сумма базовых") }
    var possibleAbilities: String { t("가능한 특성", "Possible abilities", "可能な特性", "Habilidades posibles", "Talents possibles", "Habilidades possíveis", "Mögliche Fähigkeiten", "Возможные способности") }
    var pokedexEntryTitle: String { t("도감 설명", "Dex entry", "図鑑説明", "Entrada de la Pokédex", "Entrée du Pokédex", "Entrada da Pokédex", "Pokédex-Eintrag", "Запись в Покедексе") }
    var pokedexEntryUnavailable: String { t("도감 설명을 불러오지 못했다.", "Dex entry could not be loaded.", "図鑑説明を読み込めませんでした。", "No se pudo cargar la entrada de la Pokédex.", "Impossible de charger l’entrée du Pokédex.", "Não foi possível carregar a entrada da Pokédex.", "Der Pokédex-Eintrag konnte nicht geladen werden.", "Не удалось загрузить запись Покедекса.") }
    func genderLabel(_ gender: PokemonGender?) -> String {
        switch gender {
        case .male: return t("수컷", "Male", "オス", "Macho", "Mâle", "Macho", "Männlich", "Самец")
        case .female: return t("암컷", "Female", "メス", "Hembra", "Femelle", "Fêmea", "Weiblich", "Самка")
        case .genderless: return t("무성", "Genderless", "性別不明", "Sin género", "Asexué", "Sem gênero", "Geschlechtslos", "Бесполый")
        case nil: return "—"
        }
    }
    func statLabel(_ stat: String) -> String {
        switch stat {
        case "hp": return "HP"
        case "attack": return t("공격", "Attack", "こうげき", "Ataque", "Attaque", "Ataque", "Angriff", "Атака")
        case "defense": return t("방어", "Defense", "ぼうぎょ", "Defensa", "Défense", "Defesa", "Vert.", "Защита")
        case "special-attack": return t("특공", "Sp. Atk", "とくこう", "At. Esp.", "Atq. Spé.", "Atq. Esp.", "Sp.-Ang.", "Сп. атака")
        case "special-defense": return t("특방", "Sp. Def", "とくぼう", "Def. Esp.", "Déf. Spé.", "Def. Esp.", "Sp.-Vert.", "Сп. защита")
        case "speed": return t("스피드", "Speed", "すばやさ", "Velocidad", "Vitesse", "Velocidade", "Initiative", "Скорость")
        default: return stat
        }
    }
    // 상태 한 줄
    var statusEgg: String { t("곧 깨어난다.", "Hatching soon.", "もうすぐ孵化します。", "Está a punto de eclosionar.", "Bientôt l'éclosion.", "Vai chocar logo.", "Schlüpft bald.", "Скоро вылупится.") }
    var statusIdle: String { t("쉬고 있다.", "Resting.", "休んでいます。", "Está descansando.", "Se repose.", "Está descansando.", "Ruht sich aus.", "Отдыхает.") }
    var statusWorking: String { t("성장하고 있다.", "Growing.", "成長しています。", "Está creciendo.", "En pleine croissance.", "Está crescendo.", "Wächst gerade.", "Растёт.") }
    var statusFocus: String { t("집중하고 있다.", "Focusing.", "集中しています。", "Está concentrado.", "Très concentré.", "Está concentrado.", "Ist konzentriert.", "Сосредоточен.") }
    var statusTired: String { t("한도가 얼마 남지 않았다.", "Not much of the limit is left.", "上限まで残りわずかです。", "Queda poco del límite.", "Il ne reste pas beaucoup avant la limite.", "Resta pouco do limite.", "Vom Limit ist nicht mehr viel übrig.", "До лимита осталось немного.") }
    var statusSleep: String { t("자고 있다.", "Sleeping.", "眠っています。", "Está durmiendo.", "En train de dormir.", "Está dormindo.", "Schläft.", "Спит.") }
    func statusEvolved(_ name: String) -> String { t("\(KoreanParticle.direction.attach(to: name)) 진화했다!", "Evolved into \(name)!", "\(name) に進化しました！", "¡Evolucionó a \(name)!", "A évolué en \(name) !", "Evoluiu para \(name)!", "Hat sich zu \(name) entwickelt!", "Эволюционировал в \(name)!") }
    var statusGrew: String { t("성장했다!", "It grew!", "成長しました！", "¡Ha crecido!", "Il a grandi !", "Cresceu!", "Ist gewachsen!", "Подрос!") }

    // MARK: companion 이벤트 시스템 알림
    var notifHatchTitle: String { t("🥚 부화!", "🥚 Hatched!", "🥚 孵化！", "🥚 ¡Eclosionó!", "🥚 Éclosion !", "🥚 Chocou!", "🥚 Geschlüpft!", "🥚 Вылупился!") }
    func notifHatchBody(_ name: String) -> String { t("알에서 \(KoreanParticle.subject.attach(to: name)) 태어났다!", "\(name) hatched from the egg!", "タマゴから \(name) が生まれました！", "¡\(name) salió del huevo!", "\(name) est sorti de l'œuf !", "\(name) saiu do ovo!", "\(name) ist aus dem Ei geschlüpft!", "Из яйца вылупился \(name)!") }
    var notifShinyHatchTitle: String { t("✨ 이로치 포켓몬!", "✨ Shiny Pokémon!", "✨ 色違いポケモン！", "✨ ¡Pokémon variocolor!", "✨ Pokémon chromatique !", "✨ Pokémon shiny!", "✨ Schillerndes Pokémon!", "✨ Шайни-покемон!") }
    /// 실제 판정에 쓴 분모를 받는다 — 부적이 있으면 64 가 아니다.
    func notifShinyHatchBody(_ name: String, odds: UInt64) -> String { t("이로치 \(KoreanParticle.subject.attach(to: name)) 태어났다! (1/\(odds))", "A shiny \(name) hatched! (1 in \(odds))", "色違いの \(name) が生まれました！(1/\(odds))", "¡Nació un \(name) variocolor! (1 entre \(odds))", "Un \(name) chromatique est né ! (1 sur \(odds))", "Nasceu um \(name) shiny! (1 em \(odds))", "Ein schillerndes \(name) ist geschlüpft! (1/\(odds))", "Вылупился шайни \(name)! (шанс 1 к \(odds))") }
    // MARK: 기도하기 (알 위약 버튼)
    func prayerBornWith(_ n: Int) -> String { t("기도 \(n)번 받고 태어남", "Born after \(n) prayers", "お祈り\(n)回を受けて誕生", "Nació tras \(n) oraciones", "Né après \(n) prières", "Nasceu após \(n) orações", "Geboren nach \(n) Gebeten", "Родился после \(n) молитв") }
    var prayerReachedHeaven: String { t("기도가 하늘에 닿았다.", "Your prayers reached the heavens.", "祈りは天に届きました。", "Tus plegarias llegaron al cielo.", "Tes prières sont montées jusqu'au ciel.", "Suas preces chegaram aos céus.", "Deine Gebete haben den Himmel erreicht.", "Молитвы дошли до небес.") }

    // MARK: Original trainer (#100)
    var trainerNameLabel: String { t("트레이너 이름", "Trainer name", "トレーナー名", "Nombre de entrenador", "Nom de dresseur", "Nome do treinador", "Trainername", "Имя тренера") }
    var originalTrainerLabel: String { t("어버이", "Original Trainer", "おや", "EO", "DO", "TO", "OT", "Исходный тренер") }
    var trainerUnknown: String { t("알 수 없음", "Unknown", "不明", "Desconocido", "Inconnu", "Desconhecido", "Unbekannt", "Неизвестно") }

    /// Prayers per quip (and per usage refresh): the joke advances every 30 prayers.
    static let prayersPerQuip = 30
    static let prayerQuipCount = 11

    /// Index into the ordered quip list: `count / 30`, capped at the last one. nil at 0 prayers (nothing to say yet).
    static func prayerQuipIndex(_ prayers: Int) -> Int? {
        guard prayers > 0 else { return nil }
        return min(prayers / prayersPerQuip, prayerQuipCount - 1)
    }

    /// Floating-pet hover line: "{n} prayers · {quip}".
    func prayerHoverLine(_ n: Int) -> String {
        guard n > 0 else { return "" }
        let count = n == 1
            ? t("기도 1회", "1 prayer", "お祈り1回", "1 oración", "1 prière", "1 oração", "1 Gebet", "Молитв: 1")
            : t("기도 \(n)회", "\(n) prayers", "お祈り\(n)回", "\(n) oraciones", "\(n) prières", "\(n) orações", "\(n) Gebete", "Молитв: \(n)")
        return count + " · " + prayerQuip(n)
    }

    func prayerQuip(_ n: Int) -> String {
        switch Self.prayerQuipIndex(n) ?? 0 {
        case 0: return t("일단 한번 빌어봄", "just trying it out", "とりあえず祈ってみた", "probando a ver qué pasa", "juste pour essayer", "só para testar", "einfach mal ausprobiert", "просто попробовали")
        case 1: return t("하늘이 아직 확인 안 함", "heaven hasn't checked yet", "天国はまだ確認していない", "el cielo aún no lo ha revisado", "le ciel n'a pas encore regardé", "o céu ainda não conferiu", "der Himmel hat noch nicht nachgesehen", "небеса ещё не проверили")
        case 2: return t("알이 살짝 부담스러워함", "the egg feels a little pressured", "タマゴがちょっとプレッシャーを感じてる", "el huevo siente algo de presión", "l'œuf se sent un peu sous pression", "o ovo está sentindo a pressão", "dem Ei wird das langsam zu viel Druck", "яйцу слегка не по себе")
        case 3: return t("손 모으는 자세가 제법 프로", "your praying form is getting pro", "手を合わせるフォームが様になってきた", "ya rezas con técnica de profesional", "ta technique de prière devient pro", "sua pose de oração já está profissional", "deine Gebetshaltung wird professionell", "молитвенная стойка уже как у профи")
        case 4: return t("하늘 서버 응답 지연 중", "heaven's servers are lagging", "天国のサーバーが応答遅延中", "los servidores del cielo van con lag", "les serveurs du ciel rament", "os servidores do céu estão com lag", "die Server des Himmels laggen", "серверы небес лагают")
        case 5: return t("하늘 대기열 3,812번째", "you're #3,812 in heaven's queue", "天国の順番待ち3,812番目", "eres el n.º 3.812 en la cola del cielo", "tu es n° 3 812 dans la file du ciel", "você é o nº 3.812 na fila do céu", "du bist Nr. 3.812 in der Warteschlange des Himmels", "вы 3 812-й в очереди небес")
        case 6: return t("손바닥이 닳는 중", "your palms are wearing thin", "手のひらがすり減ってきた", "las palmas de tus manos se desgastan", "tes paumes s'usent", "suas palmas estão se desgastando", "deine Handflächen werden dünn", "ладони понемногу стираются")
        case 7: return t("이쯤 되면 알도 같이 빌어줌", "at this point the egg is praying with you", "ここまで来るとタマゴも一緒に祈ってる", "a estas alturas el huevo reza contigo", "à ce stade, l'œuf prie avec toi", "a essa altura o ovo reza junto", "mittlerweile betet das Ei mit", "теперь яйцо молится вместе с вами")
        case 8: return t("하늘: \"접수했습니다. 검토 후 답변드릴게요\"", "heaven: \"received, we'll get back to you\"", "天国「受け付けました。確認後ご連絡します」", "el cielo: «recibido, le responderemos»", "le ciel : « bien reçu, nous revenons vers vous »", "o céu: \"recebido, retornaremos o contato\"", "Himmel: „Eingegangen, wir melden uns bei Ihnen“", "небеса: «заявка принята, мы с вами свяжемся»")
        case 9: return t("알이 방금 \"그만…\"이라고 한 것 같음", "the egg just whispered \"please stop\"", "タマゴが今「やめて…」ってささやいた気がする", "creo que el huevo acaba de susurrar «para…»", "l'œuf vient de murmurer « arrête… »", "o ovo acabou de sussurrar \"para…\"", "das Ei hat gerade „hör auf…“ geflüstert", "яйцо только что прошептало «хватит…»")
        default: return t("이쯤 되면 운이 아니라 끈기임", "at this point it's not luck, it's patience", "ここまで来ると運じゃなく根気", "a estas alturas ya no es suerte, es paciencia", "à ce stade, ce n'est plus de la chance, c'est de la patience", "a essa altura não é sorte, é paciência", "mittlerweile ist es keine Glückssache mehr, sondern Geduld", "теперь это уже не удача, а терпение")
        }
    }

    /// Hatch notification body once the egg was prayed over; a shiny one says so.
    func notifPrayerHatchBody(_ name: String, prayers n: Int, shiny: Bool) -> String {
        if shiny {
            return t("기도 \(n)번 만에 이로치 \(KoreanParticle.subject.attach(to: name)) 태어났다!", "A shiny \(name) hatched after \(n) prayers!", "お祈り\(n)回で色違いの \(name) が生まれました！", "¡Tras \(n) oraciones salió un \(name) variocolor!", "Après \(n) prières, un \(name) chromatique est né !", "Após \(n) orações, nasceu um \(name) shiny!", "Nach \(n) Gebeten ist ein schillerndes \(name) geschlüpft!", "После \(n) молитв вылупился шайни \(name)!")
        }
        return t("기도 \(n)번 만에 \(KoreanParticle.subject.attach(to: name)) 태어났다!", "\(name) hatched after \(n) prayers!", "お祈り\(n)回で \(name) が生まれました！", "¡\(name) salió tras \(n) oraciones!", "\(name) est sorti après \(n) prières !", "\(name) saiu do ovo após \(n) orações!", "\(name) ist nach \(n) Gebeten geschlüpft!", "\(name) вылупился после \(n) молитв!")
    }
    var eggImminent: String { t("곧 태어날 것 같다!", "About to hatch!", "もうすぐ孵化！", "¡Está a punto de eclosionar!", "Sur le point d'éclore !", "Está quase chocando!", "Schlüpft gleich!", "Вот-вот вылупится!") }
    /// 첫 실행(아직 토큰 적립 0) 안내 — "왜 아무 일도 안 일어나지"를 방지.
    /// `amount` 는 부화 임계(포맷된 값).
    func eggFirstRunHint(_ amount: String) -> String {
        t("토큰을 약 \(amount)개 쓰면 부화한다.",
          "Your egg hatches after ~\(amount) tokens.",
          "約\(amount)トークンでタマゴが孵化します。",
          "Tu huevo eclosiona tras unos \(amount) de tokens.",
          "Ton œuf éclôt après environ \(amount) de tokens.",
          "O ovo choca depois de uns \(amount) de tokens.",
          "Nach etwa \(amount) Tokens schlüpft dein Ei.",
          "Яйцо вылупится примерно через \(amount) токенов.") }
    var notifEvolveTitle: String { t("✨ 진화!", "✨ Evolved!", "✨ 進化！", "✨ ¡Evolucionó!", "✨ Évolution !", "✨ Evoluiu!", "✨ Entwicklung!", "✨ Эволюция!") }
    /// Both names, so the notification and the floating pet's hover line say who evolved into what.
    func notifEvolveBody(from old: String, to new: String) -> String { t("\(KoreanParticle.subject.attach(to: old)) \(KoreanParticle.direction.attach(to: new)) 진화했다!", "\(old) evolved into \(new)!", "\(old) が \(new) に進化しました！", "¡\(old) evolucionó a \(new)!", "\(old) a évolué en \(new) !", "\(old) evoluiu para \(new)!", "\(old) hat sich zu \(new) entwickelt!", "\(old) эволюционировал в \(new)!") }
    // 메타몽 위장 리빌 — 진화 못 하는 메타몽이 첫 진화 순간 정체를 드러낸다.
    var notifDittoRevealTitle: String { t("🎭 어라? 메타몽!", "🎭 Huh? It's Ditto!", "🎭 あれ？メタモン！", "🎭 ¿Eh? ¡Es Ditto!", "🎭 Hein ? C'est Métamorph !", "🎭 Ué? É um Ditto!", "🎭 Huch? Ditto!", "🎭 Что? Это Ditto!") }
    func notifDittoRevealBody(_ disguise: String) -> String { t("\(disguise)의 정체는 메타몽이었다!", "\(disguise) was Ditto all along!", "\(disguise) の正体はメタモンでした！", "¡\(disguise) en realidad era Ditto!", "\(disguise) était en fait Métamorph !", "\(disguise) era um Ditto o tempo todo!", "\(disguise) war in Wahrheit Ditto!", "\(disguise) всё это время был Ditto!") }
    var notifShinyDittoRevealTitle: String { t("🎭✨ 어라? 이로치 메타몽!", "🎭✨ Huh? A shiny Ditto!", "🎭✨ あれ？色違いメタモン！", "🎭✨ ¿Eh? ¡Un Ditto variocolor!", "🎭✨ Hein ? Un Métamorph chromatique !", "🎭✨ Ué? Um Ditto shiny!", "🎭✨ Huch? Ein schillerndes Ditto!", "🎭✨ Что? Шайни-Ditto!") }
    /// 확률을 적지 않는다 — 이로치는 부화 때 굴렸고, 그때의 부적 보유 여부는 저장되지 않는다.
    func notifShinyDittoRevealBody(_ disguise: String) -> String { t("\(disguise)의 정체는 이로치 메타몽이었다!", "\(disguise) was a shiny Ditto all along!", "\(disguise) の正体は色違いのメタモンでした！", "¡\(disguise) en realidad era un Ditto variocolor!", "\(disguise) était en fait un Métamorph chromatique !", "\(disguise) era um Ditto shiny o tempo todo!", "\(disguise) war in Wahrheit ein schillerndes Ditto!", "\(disguise) всё это время был шайни-Ditto!") }

    // MARK: 세대(지역) 도감 완성 — 지역 이름·진행·완성 알림·배지
    func regionName(_ region: PokedexRegion) -> String {
        switch region {
        case .kanto: return t("관동", "Kanto", "カントー", "Kanto", "Kanto", "Kanto", "Kanto", "Канто")
        case .johto: return t("성도", "Johto", "ジョウト", "Johto", "Johto", "Johto", "Johto", "Джото")
        case .hoenn: return t("호연", "Hoenn", "ホウエン", "Hoenn", "Hoenn", "Hoenn", "Hoenn", "Хоэнн")
        case .sinnoh: return t("신오", "Sinnoh", "シンオウ", "Sinnoh", "Sinnoh", "Sinnoh", "Sinnoh", "Синно")
        case .unova: return t("하나", "Unova", "イッシュ", "Teselia", "Unys", "Unova", "Einall", "Юнова")
        case .kalos: return t("칼로스", "Kalos", "カロス", "Kalos", "Kalos", "Kalos", "Kalos", "Калос")
        case .alola: return t("알로라", "Alola", "アローラ", "Alola", "Alola", "Alola", "Alola", "Алола")
        case .galar: return t("가라르", "Galar", "ガラル", "Galar", "Galar", "Galar", "Galar", "Галар")
        case .paldea: return t("팔데아", "Paldea", "パルデア", "Paldea", "Paldea", "Paldea", "Paldea", "Палдея")
        }
    }

    /// Accessible label for a region filter chip, e.g. "Kanto 87/151".
    func dexRegionProgressLabel(_ region: PokedexRegion, owned: Int, total: Int) -> String {
        "\(regionName(region)) \(owned)/\(total)"
    }

    /// Accessible label for the header's owned count, e.g. "National Dex 4/1025".
    func dexNationalProgressLabel(owned: Int, total: Int) -> String {
        "\(dexNationalLabel) \(owned)/\(total)"
    }

    var dexNationalLabel: String {
        t("전국도감", "National Dex", "全国図鑑", "Pokédex Nacional", "Pokédex national", "Pokédex Nacional", "National-Dex", "Национальный Покедекс")
    }

    var dexUnownLabel: String {
        t("안농 도감", "Unown collection", "アンノーン図鑑", "Colección Unown", "Collection Zarbi", "Coleção Unown", "Icognito-Sammlung", "Коллекция Анноун")
    }

    /// Help/tooltip text for an earned completion medal in the header strip.
    func dexBadgeLabel(_ badge: DexBadge) -> String {
        switch badge {
        case .region(let r):
            return t("\(regionName(r)) 도감 완성", "\(regionName(r)) Dex complete", "\(regionName(r))図鑑コンプリート",
                     "Pokédex de \(regionName(r)) completada", "Pokédex de \(regionName(r)) terminé",
                     "Pokédex de \(regionName(r)) completa", "\(regionName(r))-Dex komplett", "Покедекс \(regionName(r)) завершён")
        case .regionShiny(let r):
            return t("\(regionName(r)) 이로치 도감 완성", "Shiny \(regionName(r)) Dex complete", "\(regionName(r)) 色違い図鑑コンプリート",
                     "Pokédex variocolor de \(regionName(r)) completada", "Pokédex chromatique de \(regionName(r)) terminé",
                     "Pokédex shiny de \(regionName(r)) completa", "Schillernde \(regionName(r))-Dex komplett", "Шайни-Покедекс \(regionName(r)) завершён")
        case .unown:
            return t("안농 도감 완성", "Unown collection complete", "アンノーン図鑑コンプリート", "Colección Unown completada",
                     "Collection Zarbi terminée", "Coleção Unown completa", "Icognito-Sammlung komplett", "Коллекция Анноун завершена")
        case .national:
            return t("전국도감 완성", "National Dex complete", "全国図鑑コンプリート", "Pokédex Nacional completada",
                     "Pokédex national terminé", "Pokédex Nacional completa", "National-Dex komplett", "Национальный Покедекс завершён")
        case .nationalShiny:
            return t("전국 이로치 도감 완성", "Shiny National Dex complete", "色違い全国図鑑コンプリート", "Pokédex Nacional variocolor completada",
                     "Pokédex national chromatique terminé", "Pokédex Nacional shiny completa", "Schillernde National-Dex komplett", "Шайни Национальный Покедекс завершён")
        }
    }

    func notifDexRegionCompleteTitle(_ region: String) -> String {
        t("🏅 \(region) 도감 완성!", "🏅 \(region) Dex complete!", "🏅 \(region)図鑑コンプリート！", "🏅 ¡Pokédex de \(region) completada!",
          "🏅 Pokédex de \(region) terminé !", "🏅 Pokédex de \(region) completa!", "🏅 \(region)-Dex komplett!", "🏅 Покедекс \(region) завершён!")
    }
    func notifDexRegionCompleteBody(_ region: String) -> String {
        t("\(region)지방의 포켓몬을 모두 모았다!", "You've caught every Pokémon in \(region)!", "\(region)地方のすべてのポケモンを集めました！",
          "¡Has capturado todos los Pokémon de \(region)!", "Tu as capturé tous les Pokémon de \(region) !",
          "Você capturou todos os Pokémon de \(region)!", "Du hast alle Pokémon aus \(region) gefangen!", "Вы поймали всех покемонов региона \(region)!")
    }

    func notifDexRegionShinyCompleteTitle(_ region: String) -> String {
        t("✨ \(region) 이로치 도감 완성!", "✨ Shiny \(region) Dex complete!", "✨ \(region) 色違い図鑑コンプリート！", "✨ ¡Pokédex variocolor de \(region) completada!",
          "✨ Pokédex chromatique de \(region) terminé !", "✨ Pokédex shiny de \(region) completa!", "✨ Schillernde \(region)-Dex komplett!", "✨ Шайни-Покедекс \(region) завершён!")
    }
    func notifDexRegionShinyCompleteBody(_ region: String) -> String {
        t("\(region)지방의 이로치를 모두 모았다!", "You've caught a shiny of every Pokémon in \(region)!", "\(region)地方のすべてのポケモンを色違いで集めました！",
          "¡Has capturado un variocolor de cada Pokémon de \(region)!", "Tu as capturé un chromatique de chaque Pokémon de \(region) !",
          "Você capturou um shiny de cada Pokémon de \(region)!", "Du hast ein schillerndes Exemplar jedes Pokémon aus \(region)!", "Вы поймали шайни каждого покемона региона \(region)!")
    }

    var notifDexUnownCompleteTitle: String {
        t("🔤 안농 도감 완성!", "🔤 Unown collection complete!", "🔤 アンノーン図鑑コンプリート！", "🔤 ¡Colección Unown completada!",
          "🔤 Collection Zarbi terminée !", "🔤 Coleção Unown completa!", "🔤 Icognito-Sammlung komplett!", "🔤 Коллекция Анноун завершена!")
    }
    var notifDexUnownCompleteBody: String {
        t("안농의 28가지 모습을 모두 모았다!", "You've collected all 28 Unown forms!", "28種類のアンノーンをすべて集めました！",
          "¡Has reunido las 28 formas de Unown!", "Tu as réuni les 28 formes de Zarbi !",
          "Você reuniu todas as 28 formas de Unown!", "Du hast alle 28 Icognito-Formen gesammelt!", "Вы собрали все 28 форм Анноуна!")
    }

    var notifDexNationalCompleteTitle: String {
        t("🌍 전국도감 완성!", "🌍 National Dex complete!", "🌍 全国図鑑コンプリート！", "🌍 ¡Pokédex Nacional completada!",
          "🌍 Pokédex national terminé !", "🌍 Pokédex Nacional completa!", "🌍 National-Dex komplett!", "🌍 Национальный Покедекс завершён!")
    }
    var notifDexNationalCompleteBody: String {
        t("모든 지방의 포켓몬을 모두 모았다!", "You've caught every Pokémon from every region!", "全地方のすべてのポケモンを集めました！",
          "¡Has capturado todos los Pokémon de todas las regiones!", "Tu as capturé tous les Pokémon de toutes les régions !",
          "Você capturou todos os Pokémon de todas as regiões!", "Du hast alle Pokémon aller Regionen gefangen!", "Вы поймали всех покемонов всех регионов!")
    }

    var notifDexNationalShinyCompleteTitle: String {
        t("✨ 전국 이로치 도감 완성!", "✨ Shiny National Dex complete!", "✨ 色違い全国図鑑コンプリート！", "✨ ¡Pokédex Nacional variocolor completada!",
          "✨ Pokédex national chromatique terminé !", "✨ Pokédex Nacional shiny completa!", "✨ Schillernde National-Dex komplett!", "✨ Шайни Национальный Покедекс завершён!")
    }
    var notifDexNationalShinyCompleteBody: String {
        t("모든 포켓몬의 이로치를 모았다!", "You've caught a shiny of every Pokémon!", "すべてのポケモンの色違いを集めました！",
          "¡Has capturado un variocolor de cada Pokémon!", "Tu as capturé un chromatique de chaque Pokémon !",
          "Você capturou um shiny de cada Pokémon!", "Du hast ein schillerndes Exemplar jedes Pokémon!", "Вы поймали шайни каждого покемона!")
    }

    // MARK: Claude 한도 토큰 갱신 오류 (친절 안내)
    func limitRefreshHTTPError(_ status: Int) -> String {
        if status == 401 || status == 403 {
            return t(
                "Claude 로그인이 만료됐거나 권한이 없다. (\(status)) Claude Code에 다시 로그인할 것.",
                "Claude sign-in is expired or unauthorized (\(status)). Sign in to Claude Code again.",
                "Claude のログインが期限切れか権限がありません (\(status))。Claude Code に再度サインインしてください。",
                "El inicio de sesión de Claude expiró o no tiene permisos (\(status)). Vuelve a iniciar sesión en Claude Code.",
                "La connexion Claude a expiré ou n'est pas autorisée (\(status)). Reconnecte-toi à Claude Code.",
                "O login do Claude expirou ou não tem permissão (\(status)). Faça login de novo no Claude Code.",
                "Deine Claude-Anmeldung ist abgelaufen oder nicht berechtigt (\(status)). Melde dich erneut bei Claude Code an.",
                "Вход в Claude истёк или недействителен (\(status)). Войдите в Claude Code снова.")
        }
        return t("Claude 한도 조회 실패 (\(status)).", "Failed to fetch Claude limits (\(status)).", "Claude の上限取得に失敗しました (\(status))。", "No se pudieron obtener los límites de Claude (\(status)).", "Échec de récupération des limites Claude (\(status)).", "Não foi possível obter os limites do Claude (\(status)).", "Claude-Limits konnten nicht abgerufen werden (\(status)).", "Не удалось получить лимиты Claude (\(status)).")
    }
    var limitRefreshNoCredential: String {
        t("Claude 로그인 정보가 없다. Claude Code에 로그인할 것.",
          "No Claude credential found. Sign in to Claude Code.",
          "Claude の認証情報が見つかりません。Claude Code にサインインしてください。",
          "No se encontró ninguna credencial de Claude. Inicia sesión en Claude Code.",
          "Aucun identifiant Claude trouvé. Connecte-toi à Claude Code.",
          "Nenhuma credencial do Claude encontrada. Faça login no Claude Code.",
          "Keine Claude-Anmeldedaten gefunden. Melde dich bei Claude Code an.",
          "Учётные данные Claude не найдены. Войдите в Claude Code.")
    }
    var limitRefreshReauthNeeded: String {
        t("Claude 로그인 정보가 없다. Claude Code에서 `/login`을 실행할 것.",
          "Your Claude credential has no account sign-in. Run `/login` in Claude Code.",
          "Claude の認証情報にアカウントのサインインがありません。Claude Code で `/login` を実行してください。",
          "Tu credencial de Claude no tiene una sesión de cuenta. Ejecuta `/login` en Claude Code.",
          "Ton identifiant Claude n'a pas de connexion de compte. Lance `/login` dans Claude Code.",
          "A credencial do Claude não está associada a nenhuma conta. Rode `/login` no Claude Code.",
          "Deine Claude-Anmeldedaten enthalten keine Kontoanmeldung. Führe `/login` in Claude Code aus.",
          "В учётных данных Claude нет входа в аккаунт. Выполните `/login` в Claude Code.")
    }
    var limitRefreshGeneric: String {
        t("Claude 한도를 불러오지 못했다. 잠시 후 다시 시도할 것.",
          "Couldn't fetch Claude limits. Please try again shortly.",
          "Claude の上限取得に失敗しました。しばらくして再試行してください。",
          "No se pudieron obtener los límites de Claude. Inténtalo de nuevo en unos momentos.",
          "Impossible de récupérer les limites Claude. Réessaie dans un instant.",
          "Não foi possível obter os limites do Claude. Tente de novo daqui a pouco.",
          "Claude-Limits konnten nicht abgerufen werden. Versuch es gleich noch einmal.",
          "Не удалось получить лимиты Claude. Попробуйте чуть позже.")
    }
    var limitRefreshRateLimited: String {
        t("Claude 한도 조회가 잠시 막혔다. (429) 자동으로 다시 시도한다.",
          "Claude limit checks are temporarily rate-limited (429). Retrying automatically.",
          "Claude の上限取得が一時的に制限されています (429)。自動的に再試行します。",
          "Las comprobaciones de límites de Claude están temporalmente limitadas (429). Se reintentará automáticamente.",
          "Les vérifications de limites Claude sont temporairement restreintes (429). Nouvelle tentative automatique.",
          "As consultas de limite do Claude estão temporariamente restringidas (429). Vamos tentar de novo automaticamente.",
          "Claude-Limitabfragen sind vorübergehend eingeschränkt (429). Es wird automatisch erneut versucht.",
          "Проверки лимитов Claude временно ограничены (429). Повторим автоматически.")
    }

    // MARK: Claude 세션 만료(401) 안내
    var claudeAuthExpiredTitle: String {
        t("Claude 세션이 만료됐다",
          "Claude session expired",
          "Claude セッション期限切れ",
          "Sesión de Claude expirada",
          "Session Claude expirée",
          "Sessão do Claude expirada",
          "Claude-Sitzung abgelaufen",
          "Сессия Claude истекла")
    }
    var claudeAuthExpiredHint: String {
        t("만료되기 전의 값이다. Claude Code를 실행하면 갱신된다.",
          "Values shown are from before expiry. Run Claude Code to refresh them.",
          "表示値は期限切れ前のものです。Claude Code を実行すると更新されます。",
          "Los valores mostrados son de antes de la expiración. Ejecuta Claude Code para actualizarlos.",
          "Les valeurs affichées datent d'avant l'expiration. Lance Claude Code pour les actualiser.",
          "Os valores exibidos são de antes da expiração. Rode o Claude Code para atualizá-los.",
          "Die angezeigten Werte stammen von vor dem Ablauf. Starte Claude Code, um sie zu aktualisieren.",
          "Показаны данные до истечения сессии. Запустите Claude Code, чтобы обновить их.")
    }
    func additionalAccountExpiredHint(_ folder: String) -> String {
        t("CLAUDE_CONFIG_DIR=\(folder)로 Claude Code를 실행한 뒤 다시 시도할 것.",
          "Run Claude Code with CLAUDE_CONFIG_DIR=\(folder), then retry.",
          "CLAUDE_CONFIG_DIR=\(folder) で Claude Code を実行してから再試行してください。",
          "Ejecuta Claude Code con CLAUDE_CONFIG_DIR=\(folder) y reinténtalo.",
          "Lance Claude Code avec CLAUDE_CONFIG_DIR=\(folder), puis réessaie.",
          "Rode o Claude Code com CLAUDE_CONFIG_DIR=\(folder) e tente de novo.",
          "Starte Claude Code mit CLAUDE_CONFIG_DIR=\(folder) und versuch es dann erneut.",
          "Запустите Claude Code с CLAUDE_CONFIG_DIR=\(folder), затем повторите попытку.")
    }
    var retry: String { t("다시 시도", "Retry", "再試行", "Reintentar", "Réessayer", "Tentar de novo", "Erneut versuchen", "Повторить") }

    // MARK: Antigravity 세션 만료(401) 안내 — Claude 쪽과 동일 문안 구조로 통일
    var antigravityAuthExpiredTitle: String {
        t("Antigravity 세션이 만료됐다",
          "Antigravity session expired",
          "Antigravity セッション期限切れ",
          "Sesión de Antigravity expirada",
          "Session Antigravity expirée",
          "Sessão do Antigravity expirada",
          "Antigravity-Sitzung abgelaufen",
          "Сессия Antigravity истекла")
    }
    var antigravityAuthExpiredHint: String {
        t("Antigravity IDE를 실행하면 갱신된다.",
          "Run Antigravity IDE to refresh it.",
          "Antigravity IDE を実行すると更新されます。",
          "Ejecuta Antigravity IDE para actualizarla.",
          "Lance Antigravity IDE pour actualiser.",
          "Abra o Antigravity IDE para atualizar.",
          "Starte Antigravity IDE, um sie zu aktualisieren.",
          "Запустите Antigravity IDE, чтобы обновить.")
    }

    // MARK: OpenCode Go 공식 한도
    var openCodeGoMonthly: String {
        t("월간", "Monthly", "月間", "Mensual", "Mensuel", "Mensal", "Monatlich", "Месяц")
    }
    var openCodeGoAuthExpiredTitle: String {
        t("OpenCode Go 키가 거부됐다",
          "OpenCode Go key rejected",
          "OpenCode Go キーが拒否されました",
          "Clave de OpenCode Go rechazada",
          "Clé OpenCode Go refusée",
          "Chave do OpenCode Go recusada",
          "OpenCode-Go-Schlüssel abgelehnt",
          "Ключ OpenCode Go отклонён")
    }
    var openCodeGoAuthExpiredHint: String {
        t("OpenCode에서 /connect로 키를 다시 연결할 것.",
          "Reconnect your OpenCode Go key with /connect in OpenCode.",
          "OpenCode で /connect を使って OpenCode Go キーを再接続してください。",
          "Vuelve a conectar tu clave de OpenCode Go con /connect en OpenCode.",
          "Reconnecte ta clé OpenCode Go avec /connect dans OpenCode.",
          "Reconecte sua chave do OpenCode Go com /connect no OpenCode.",
          "Verbinde deinen OpenCode-Go-Schlüssel in OpenCode mit /connect neu.",
          "Подключите ключ OpenCode Go заново командой /connect в OpenCode.")
    }

    // MARK: Grok 공식 한도(크레딧)
    func grokCreditPeriod(weekly: Bool, monthly: Bool) -> String {
        if weekly {
            return t("주간 크레딧", "Weekly credits", "週間クレジット", "Créditos semanales", "Crédits hebdo", "Créditos semanais", "Wöchentliche Credits", "Кредиты на неделю")
        }
        if monthly {
            return t("월간 크레딧", "Monthly credits", "月間クレジット", "Créditos mensuales", "Crédits mensuels", "Créditos mensais", "Monatliche Credits", "Кредиты на месяц")
        }
        return t("크레딧", "Credits", "クレジット", "Créditos", "Crédits", "Créditos", "Credits", "Кредиты")
    }
    var grokAuthExpiredTitle: String {
        t("Grok 로그인이 만료됐다",
          "Grok login expired",
          "Grok のログイン期限切れ",
          "Sesión de Grok expirada",
          "Connexion Grok expirée",
          "Login do Grok expirado",
          "Grok-Anmeldung abgelaufen",
          "Вход в Grok истёк")
    }
    var grokAuthExpiredHint: String {
        t("Grok CLI를 실행하면 갱신된다. 안 되면 grok login을 실행할 것.",
          "Run Grok CLI to refresh the login, or run grok login.",
          "Grok CLI を実行するとログインが更新されます。だめなら grok login を実行してください。",
          "Ejecuta Grok CLI para renovar la sesión, o ejecuta grok login.",
          "Lance Grok CLI pour renouveler la connexion, ou lance grok login.",
          "Abra o Grok CLI para renovar o login, ou rode grok login.",
          "Starte Grok CLI, um die Anmeldung zu erneuern, oder führe grok login aus.",
          "Запустите Grok CLI, чтобы обновить вход, или выполните grok login.")
    }

    // MARK: Cursor 공식 한도(월간 포함 allowance)
    var cursorMonthlyIncluded: String {
        t("월간 포함 allowance", "Monthly included", "月間 included", "Incluido mensual", "Inclus mensuel", "Incluso mensal", "Monatlich inklusive", "Включено в месяц")
    }
    var cursorAutoUsage: String {
        t("Auto 사용", "Auto usage", "Auto 使用", "Uso Auto", "Usage Auto", "Uso Auto", "Auto-Nutzung", "Расход Auto")
    }
    var cursorApiUsage: String {
        t("API 사용", "API usage", "API 使用", "Uso API", "Usage API", "Uso API", "API-Nutzung", "Расход API")
    }
    func cursorRemainingSpend(_ amount: String) -> String {
        t("\(amount) 남음", "\(amount) left", "残り \(amount)", "Quedan \(amount)", "Reste \(amount)", "Restam \(amount)", "\(amount) übrig", "Осталось \(amount)")
    }
    var cursorAuthExpiredTitle: String {
        t("Cursor 세션이 만료됐다",
          "Cursor session expired",
          "Cursor セッション期限切れ",
          "Sesión de Cursor expirada",
          "Session Cursor expirée",
          "Sessão do Cursor expirada",
          "Cursor-Sitzung abgelaufen",
          "Сессия Cursor истекла")
    }
    var cursorAuthExpiredHint: String {
        t("Cursor IDE에 다시 로그인할 것.",
          "Sign in to Cursor IDE again.",
          "Cursor IDE に再度サインインしてください。",
          "Vuelve a iniciar sesión en Cursor IDE.",
          "Reconnecte-toi à Cursor IDE.",
          "Entre de novo no Cursor IDE.",
          "Melde dich erneut in Cursor IDE an.",
          "Снова войдите в Cursor IDE.")
    }

    // MARK: 업데이트 알림
    func updateAvailable(_ version: String, current: String) -> String {
        t("🆕 v\(version) 사용 가능 (현재 \(current))",
          "🆕 v\(version) available (you have \(current))",
          "🆕 v\(version) が利用可能（現在 \(current)）",
          "🆕 v\(version) disponible (tienes \(current))",
          "🆕 v\(version) disponible (tu as \(current))",
          "🆕 v\(version) disponível (você tem \(current))",
          "🆕 v\(version) verfügbar (installiert: \(current))",
          "🆕 Доступна v\(version) (у вас \(current))")
    }
    var updateButton: String { t("업데이트", "Update", "更新", "Actualizar", "Mettre à jour", "Instalar", "Aktualisieren", "Обновить") }
    var skipThisVersion: String { t("이 버전 건너뛰기", "Skip this version", "このバージョンをスキップ", "Omitir esta versión", "Ignorer cette version", "Ignorar esta versão", "Diese Version überspringen", "Пропустить эту версию") }
    func skippedVersion(_ version: String) -> String {
        t("건너뛴 버전: v\(version)",
          "You skipped v\(version)",
          "v\(version) をスキップしました",
          "Omitiste la v\(version)",
          "Tu as ignoré la v\(version)",
          "Você ignorou a v\(version)",
          "Du hast v\(version) übersprungen",
          "Вы пропустили v\(version)")
    }
    var showSkippedAgain: String { t("다시 알리기", "Show again", "もう一度表示", "Mostrar de nuevo", "Afficher à nouveau", "Mostrar de novo", "Wieder anzeigen", "Показать снова") }
    var updating: String { t("업데이트 중…", "Updating…", "更新中…", "Actualizando…", "Mise à jour…", "Atualizando…", "Wird aktualisiert…", "Обновление…") }
    var updateSectionTitle: String { t("업데이트", "Updates", "アップデート", "Actualizaciones", "Mises à jour", "Atualizações", "Aktualisierungen", "Обновления") }
    var updateNotificationsLabel: String { t("업데이트 알림", "Update notifications", "アップデート通知", "Notificaciones de actualización", "Notifications de mise à jour", "Notificações de atualização", "Hinweise auf Aktualisierungen", "Уведомления об обновлениях") }
    var checkForUpdatesLabel: String { t("업데이트 확인", "Check for updates", "アップデートを確認", "Buscar actualizaciones", "Rechercher des mises à jour", "Buscar atualizações", "Nach Aktualisierungen suchen", "Проверять обновления") }
    var checkNowButton: String { t("지금 확인", "Check now", "今すぐ確認", "Comprobar ahora", "Vérifier maintenant", "Buscar agora", "Jetzt prüfen", "Проверить сейчас") }
    func updateFound(_ version: String) -> String { t("새 버전: v\(version)", "Version \(version) is available", "バージョン \(version) が利用可能です", "La versión \(version) está disponible", "La version \(version) est disponible", "A versão \(version) está disponível", "Version \(version) ist verfügbar", "Доступна версия \(version)") }
    func upToDate(_ version: String) -> String { t("최신 버전이다 (v\(version))", "You're on the latest (v\(version))", "最新です (v\(version))", "Tienes la última versión (v\(version))", "Tu as la dernière version (v\(version))", "Você está na última versão (v\(version))", "Du hast die neueste Version (v\(version))", "У вас последняя версия (v\(version))") }

    // MARK: 알림
    var notifCritical: String { t("한도 임박", "Limit imminent", "上限切迫", "Límite inminente", "Limite imminente", "Limite iminente", "Limit fast erreicht", "Лимит почти исчерпан") }
    var notifWarning: String { t("한도 경고", "Limit warning", "上限警告", "Aviso de límite", "Alerte de limite", "Aviso de limite", "Limit-Warnung", "Лимит близко") }
    func notifBody(_ name: String, _ percent: String) -> String {
        t("\(name) 한도 \(percent) 사용", "\(name) at \(percent)", "\(name) 上限 \(percent) 使用", "\(name) al \(percent)", "\(name) à \(percent)", "\(name) em \(percent)", "\(name): \(percent) verbraucht", "\(name): \(percent)")
    }
    var claudeFiveHour: String { t("Claude 5시간 세션", "Claude 5-hour session", "Claude 5時間セッション", "Sesión de 5 horas de Claude", "Session de 5 h de Claude", "Sessão de 5 horas do Claude", "Claude-5-Stunden-Sitzung", "Claude: 5-часовая сессия") }
    var claudeWeekly: String { t("Claude 주간", "Claude weekly", "Claude 週間", "Semanal de Claude", "Claude hebdo", "Semanal do Claude", "Claude – wöchentlich", "Claude: неделя") }
    var codexPersonalLimit: String { t("Codex 개인 한도", "Codex personal limit", "Codex 個人上限", "Límite personal de Codex", "Limite personnelle Codex", "Limite pessoal do Codex", "Persönliches Codex-Limit", "Личный лимит Codex") }

    // MARK: 가방 / 아이템
    var bag: String { t("가방", "Bag", "バッグ", "Bolsa", "Sac", "Bolsa", "Beutel", "Сумка") }
    var bagEmptyTitle: String { t("가방이 비어 있다!", "Your bag is empty!", "バッグは空っぽです！", "¡Tu bolsa está vacía!", "Ton sac est vide !", "Sua bolsa está vazia!", "Dein Beutel ist leer!", "Сумка пуста!") }
    var cancel: String { t("취소", "Cancel", "キャンセル", "Cancelar", "Annuler", "Cancelar", "Abbrechen", "Отменить") }

    /// 아이템 표시명 — species 처럼 공식 현지명.
    func itemName(_ kind: ItemKind) -> String {
        switch kind {
        case .shinyCharm: return t("이로치 부적", "Shiny Charm", "ひかるおまもり", "Amuleto Iris", "Charme Chroma", "Amuleto Shiny", "Schillerpin", "Шайни-талисман")
        case .expShare: return t("학습장치", "Exp. Share", "がくしゅうそうち", "Repartir Experiencia", "Multi Exp", "Compartilhar Exp.", "EP-Teiler", "Делёж опыта")
        }
    }
    /// `official` is the fetched game text; nil gives our own.
    func itemDescription(_ kind: ItemKind, official: String? = nil) -> String {
        if let official { return official }
        switch kind {
        case .shinyCharm:
            return t("지니고 있으면 빛나는 포켓몬이 태어나기 쉬워지는 이상한 부적.",
                     "A mysterious charm that makes Shiny Pokémon more likely to hatch while you have it.",
                     "持っていると色違いのポケモンが生まれやすくなる不思議なおまもり。",
                     "Un misterioso amuleto que, mientras lo tengas, hace más probable que nazca un Pokémon variocolor.",
                     "Un charme mystérieux qui augmente les chances qu'un Pokémon chromatique éclose tant que tu le possèdes.",
                     "Um amuleto misterioso que, enquanto estiver com você, aumenta a chance de nascer um Pokémon shiny.",
                     "Ein mysteriöser Pin, durch den leichter ein schillerndes Pokémon schlüpft, solange du ihn besitzt.",
                     "Загадочный талисман: пока он у вас, шанс вылупления шайни выше.")
        case .expShare:
            return t("스위치를 켜면 파티의 다른 포켓몬도 경험치를 절반 받는 장치.",
                     "A device that, when switched on, also gives the rest of your party half the experience.",
                     "スイッチを入れると、パーティの他のポケモンも経験値を半分もらえる装置。",
                     "Un dispositivo que, al encenderlo, hace que el resto del equipo también reciba la mitad de la experiencia.",
                     "Un appareil qui, une fois allumé, donne aussi la moitié de l'expérience au reste de l'équipe.",
                     "Um aparelho que, quando ligado, também dá metade da experiência ao resto da equipe.",
                     "Ein Gerät, durch das eingeschaltet auch die anderen Pokémon im Team die halbe Erfahrung erhalten.",
                     "Устройство, которое во включённом состоянии даёт половину опыта и остальной команде.")
        }
    }
    // MARK: 상점 (재화 = 사용한 토큰)
    var shop: String { t("상점", "Shop", "ショップ", "Tienda", "Boutique", "Loja", "Laden", "Магазин") }
    var spendableTokens: String { t("쓸 수 있는 토큰", "Spendable tokens", "使えるトークン", "Tokens disponibles", "Tokens disponibles", "Tokens disponíveis", "Verfügbare Tokens", "Доступно токенов") }
    var shopTabBasic: String { t("기본", "Basic", "基本", "Básicos", "Basiques", "Básicos", "Basis", "Основные") }
    var shopTabEvolutionItems: String { t("진화 도구", "Evolution Items", "進化アイテム", "Objetos de evolución", "Objets d'évolution", "Itens de evolução", "Entwicklungsitems", "Предметы эволюции") }
    var evolutionGroupStones: String { t("진화의 돌", "Evolution Stones", "進化の石", "Piedras evolutivas", "Pierres d'évolution", "Pedras de evolução", "Entwicklungssteine", "Камни эволюции") }
    var evolutionGroupUse: String { t("사용 도구", "Use Items", "使うアイテム", "Objetos de uso", "Objets à utiliser", "Itens de uso", "Nutzitems", "Предметы") }
    var shopSearchPlaceholder: String { t("도구 검색", "Search items", "どうぐを検索", "Buscar objetos", "Rechercher un objet", "Buscar itens", "Items suchen", "Поиск предметов") }
    var shopSearchNoResult: String { t("결과 없음", "No results", "結果なし", "Sin resultados", "Aucun résultat", "Sem resultados", "Keine Ergebnisse", "Нет результатов") }
    var evolutionGroupHeld: String { t("지닌 채 진화", "Held Level-Up Items", "持たせて進化", "Objetos para llevar", "Objets à tenir", "Itens para segurar", "Tragen & Aufleveln", "С собой при уровне") }
    var evolutionGroupTrade: String { t("교환", "Trade", "交換", "Intercambio", "Échange", "Troca", "Tausch", "Обмен") }
    var evolutionGroupOther: String { t("기타", "Other", "その他", "Otros", "Autres", "Outros", "Sonstige", "Прочее") }
    var bagEvolutionEmpty: String { t("진화 도구가 없다.", "No evolution items.", "進化アイテムはありません。", "No tienes objetos de evolución.", "Aucun objet d'évolution.", "Nenhum item de evolução.", "Keine Entwicklungsitems.", "Предметов эволюции нет.") }
    var bagBasicEmpty: String { t("기본 아이템이 없다.", "No basic items.", "基本アイテムはありません。", "No hay objetos básicos.", "Aucun objet de base.", "Nenhum item básico.", "Keine Basis-Items.", "Основных предметов нет.") }
    var shopHint: String { t("사용한 토큰으로 아이템을 살 수 있다.", "Spend the tokens you've used on items.", "使ったトークンでアイテムを購入できます。", "Usa los tokens que has consumido para comprar objetos.", "Dépense les tokens que tu as consommés pour acheter des objets.", "Compre itens com os tokens que você já usou.", "Mit deinen verbrauchten Tokens kannst du Gegenstände kaufen.", "Тратьте использованные токены на предметы.") }
    var buy: String { t("구매", "Buy", "購入", "Comprar", "Acheter", "Comprar", "Kaufen", "Купить") }
    func buyConfirm(_ name: String) -> String { t("\(KoreanParticle.object.attach(to: name)) 구매하겠습니까?", "Buy \(name)?", "\(name) を購入しますか？", "¿Comprar \(name)?", "Acheter \(name) ?", "Comprar \(name)?", "\(name) kaufen?", "Купить «\(name)»?") }
    var notEnoughTokens: String { t("토큰이 부족하다", "Not enough tokens", "トークンが足りません", "No tienes suficientes tokens", "Pas assez de tokens", "Tokens insuficientes", "Nicht genug Tokens", "Недостаточно токенов") }
    var shopPriceLabel: String { t("가격", "Price", "価格", "Precio", "Prix", "Preço", "Preis", "Цена") }
    var ownedAlready: String { t("보유 중", "Owned", "所持済み", "En posesión", "Possédé", "Já tem", "Im Beutel", "Уже есть") }
    var expShareOn: String { t("켜짐", "On", "オン", "Activado", "Activé", "Ligado", "An", "Вкл.") }
    var expShareOff: String { t("꺼짐", "Off", "オフ", "Desactivado", "Désactivé", "Desligado", "Aus", "Выкл.") }
    var shinyCharmEffectHint: String { t("이로치 확률 ↑ · 적용 중", "Shiny rate ↑ · active", "色違い率↑ · 適用中", "Prob. variocolor ↑ · activo", "Taux chromatique ↑ · actif", "Chance shiny ↑ · ativo", "Schillerchance ↑ · aktiv", "Шанс шайни ↑ · активен") }
    // 알 — 상점은 한 종류만 판다(등급은 내부 확률에만 쓴다, D37). tier 인자는 호출 시그니처 유지용.
    func eggName(_ tier: Rarity?) -> String {
        t("포켓몬 알", "Pokémon Egg", "ポケモンのタマゴ", "Huevo Pokémon", "Œuf Pokémon", "Ovo Pokémon", "Pokémon-Ei", "Яйцо покемона")
    }
    func eggDescription(_ tier: Rarity?) -> String {
        t("이상한 모양의 알. 어떤 알인지 모른다.",
          "An Egg with a mysterious pattern on it. What is in the Egg is unknown.",
          "不思議なもようのタマゴ。なんのタマゴかわからない。",
          "Misterioso Huevo con dibujos. Nadie sabe qué contiene.",
          "Un Œuf étrange. Personne ne sait ce qu’il contient.",
          "Um Ovo com um desenho misterioso. Ninguém sabe o que há dentro dele.",
          "Ein seltsam gemustertes Ei. Sein Inhalt liegt im Dunkeln.",
          "Яйцо с загадочным узором. Что внутри, неизвестно.")
    }
    /// 알을 살 자리가 없을 때(파티 6칸 + 모든 박스 가득) — 구매 버튼 옆 한 줄.
    var eggShopNoRoomHint: String {
        t("빈 칸이 없어 살 수 없다", "No free space to buy it", "空きマスがないので買えない",
          "No hay espacio para comprarlo", "Aucune place pour l’acheter", "Sem espaço para comprar",
          "Kein Platz zum Kaufen", "Нет места для покупки")
    }
    /// 알 구매 확인 — 무엇을 사는지와 어디에 들어가는지만 말한다.
    func eggBuyConfirm(_ eggName: String, destination: EggDestination) -> String {
        switch destination {
        case .party:
            return t("\(KoreanParticle.object.attach(to: eggName)) 사서 파티에 넣겠습니까?",
                     "Buy the \(eggName)? It will join your party.",
                     "\(eggName) を購入してパーティに入れますか？",
                     "¿Comprar \(eggName)? Se unirá a tu equipo.",
                     "Acheter \(eggName) ? Il rejoindra ton équipe.",
                     "Comprar \(eggName)? Ele entra na sua equipe.",
                     "\(eggName) kaufen? Es kommt in dein Team.",
                     "Купить «\(eggName)»? Оно попадёт в команду.")
        case .box:
            return t("\(KoreanParticle.object.attach(to: eggName)) 사서 박스에 넣겠습니까?",
                     "Buy the \(eggName)? It will go to a box.",
                     "\(eggName) を購入してボックスに入れますか？",
                     "¿Comprar \(eggName)? Irá a una caja.",
                     "Acheter \(eggName) ? Il ira dans une boîte.",
                     "Comprar \(eggName)? Ele vai para uma caixa.",
                     "\(eggName) kaufen? Es kommt in eine Box.",
                     "Купить «\(eggName)»? Оно попадёт в бокс.")
        }
    }

    // 추가 박스 — 상점 상품(D27·D32). 첫 박스는 무료, 최대 10개.
    var extraBoxName: String { t("추가 박스", "Extra Box", "追加ボックス", "Caja extra", "Boîte supplémentaire", "Caixa extra", "Zusätzliche Box", "Дополнительный бокс") }
    func extraBoxDescription(_ boxes: Int) -> String {
        t("포켓몬을 30마리 더 맡길 수 있는 박스. (\(boxes) / 최대 \(ExtraBox.maxBoxes)개)",
          "A box that holds 30 more Pokémon. (\(boxes) / up to \(ExtraBox.maxBoxes))",
          "ポケモンをあと30匹あずけられるボックス。（\(boxes) / 最大\(ExtraBox.maxBoxes)個）",
          "Una caja para guardar 30 Pokémon más. (\(boxes) / máximo \(ExtraBox.maxBoxes))",
          "Une boîte pour 30 Pokémon de plus. (\(boxes) / maximum \(ExtraBox.maxBoxes))",
          "Uma caixa para guardar mais 30 Pokémon. (\(boxes) / máximo \(ExtraBox.maxBoxes))",
          "Eine Box für 30 weitere Pokémon. (\(boxes) / maximal \(ExtraBox.maxBoxes))",
          "Бокс ещё на 30 покемонов. (\(boxes) / максимум \(ExtraBox.maxBoxes))")
    }
    func extraBoxBuyConfirm(_ boxes: Int) -> String {
        t("박스를 \(boxes + 1)개로 늘리겠습니까?", "Raise your boxes to \(boxes + 1)?", "ボックスを\(boxes + 1)個にしますか？",
          "¿Subir a \(boxes + 1) cajas?", "Passer à \(boxes + 1) boîtes ?", "Aumentar para \(boxes + 1) caixas?",
          "Auf \(boxes + 1) Boxen erhöhen?", "Увеличить число боксов до \(boxes + 1)?")
    }

    // MARK: 홈 파티 줄
    var partyMakeRepresentative: String { t("대표로", "Make lead", "代表にする", "Principal", "Principal", "Principal", "Hauptpokémon", "Основным") }
    var partySendToBox: String { t("박스로", "To box", "ボックスへ", "A la caja", "En boîte", "Para caixa", "In Box", "В бокс") }
    var partyMegaEvolve: String { t("메가진화", "Mega Evolve", "メガシンカ", "Megaevolución", "Méga-évolution", "Megaevolução", "Mega-Entwicklung", "Мега-эволюция") }
    var megaStonesGroup: String { t("메가스톤", "Mega Stones", "メガストーン", "Megapiedras", "Méga-Gemmes", "Megapedras", "Mega-Steine", "Мега-камни") }
    var notifMegaTitle: String { t("⚡ 메가진화!", "⚡ Mega Evolution!", "⚡ メガシンカ！", "⚡ ¡Megaevolución!", "⚡ Méga-évolution !", "⚡ Megaevolução!", "⚡ Mega-Entwicklung!", "⚡ Мега-эволюция!") }
    func notifMegaBody(from old: String, to new: String) -> String { t("\(KoreanParticle.subject.attach(to: old)) \(KoreanParticle.direction.attach(to: new)) 메가진화했다!", "\(old) Mega Evolved into \(new)!", "\(old) が \(new) にメガシンカしました！", "¡\(old) megaevolucionó a \(new)!", "\(old) a méga-évolué en \(new) !", "\(old) megaevoluiu para \(new)!", "\(old) hat sich zu \(new) mega-entwickelt!", "\(old) мега-эволюционировал в \(new)!") }
    var partyPrimalReversion: String { t("원시회귀", "Primal Reversion", "ゲンシカイキ", "Regresión Primigenia", "Retour Primal", "Reversão Primitiva", "Protomorphose", "Первичное возрождение") }
    var notifPrimalTitle: String { t("⚡ 원시회귀!", "⚡ Primal Reversion!", "⚡ ゲンシカイキ！", "⚡ ¡Regresión Primigenia!", "⚡ Retour Primal !", "⚡ Reversão Primitiva!", "⚡ Protomorphose!", "⚡ Первичное возрождение!") }
    func notifPrimalBody(from old: String, to new: String) -> String { t("\(KoreanParticle.subject.attach(to: old)) \(KoreanParticle.direction.attach(to: new)) 원시회귀했다!", "\(old) underwent Primal Reversion into \(new)!", "\(old) が \(new) にゲンシカイキしました！", "¡\(old) sufrió una Regresión Primigenia a \(new)!", "\(old) a subi le Retour Primal en \(new) !", "\(old) sofreu Reversão Primitiva para \(new)!", "\(old) hat sich per Protomorphose zu \(new) verwandelt!", "\(old) прошёл первичное возрождение в \(new)!") }
    func notifMegaRevertBody(from old: String, to new: String) -> String { t("\(KoreanParticle.subject.attach(to: old)) \(KoreanParticle.direction.attach(to: new)) 돌아왔다!", "\(old) reverted to \(new).", "\(old) が \(new) に戻りました。", "\(old) volvió a ser \(new).", "\(old) est redevenu \(new).", "\(old) voltou a ser \(new).", "\(old) ist wieder \(new).", "\(old) вернулся в облик \(new).") }
    var partyGigantamax: String { t("거다이맥스", "Gigantamax", "キョダイマックス", "Gigamax", "Gigamax", "Gigamax", "Gigadynamax", "Гигантамакс") }
    var notifGmaxTitle: String { t("⚡ 거다이맥스!", "⚡ Gigantamax!", "⚡ キョダイマックス！", "⚡ ¡Gigamax!", "⚡ Gigamax !", "⚡ Gigamax!", "⚡ Gigadynamax!", "⚡ Гигантамакс!") }
    func notifGmaxBody(from old: String, to new: String) -> String { t("\(KoreanParticle.subject.attach(to: old)) \(KoreanParticle.direction.attach(to: new)) 거다이맥스했다!", "\(old) Gigantamaxed into \(new)!", "\(old) が \(new) にキョダイマックスしました！", "¡\(old) gigamaxeó a \(new)!", "\(old) a gigamaxé en \(new) !", "\(old) gigamaxou para \(new)!", "\(old) hat sich zu \(new) gigadynamaximiert!", "\(old) гигантамаксировался в \(new)!") }
    var partyRelease: String { t("내보내기", "Release", "逃がす", "Liberar", "Relâcher", "Soltar", "Freilassen", "Отпустить") }
    var partyBoxesFull: String { t("박스가 가득 참", "Boxes are full", "ボックスが満員", "Cajas llenas", "Boîtes pleines", "Caixas cheias", "Boxen voll", "Боксы заполнены") }
    var partyEgg: String { t("알", "Egg", "タマゴ", "Huevo", "Œuf", "Ovo", "Ei", "Яйцо") }
    // MARK: 박스 화면
    var boxTitle: String { t("박스", "Box", "ボックス", "Caja", "Boîte", "Caixa", "Box", "Бокс") }
    func boxName(_ number: Int) -> String { t("박스 \(number)", "Box \(number)", "ボックス \(number)", "Caja \(number)", "Boîte \(number)", "Caixa \(number)", "Box \(number)", "Бокс \(number)") }
    var boxMoveToParty: String { t("파티로", "To party", "パーティへ", "Al equipo", "À l'équipe", "Para a equipe", "Ins Team", "В команду") }
    var boxPartyFull: String { t("파티가 가득 참", "Party is full", "パーティが満員", "Equipo lleno", "Équipe pleine", "Equipe cheia", "Team voll", "Команда заполнена") }
    var boxSelect: String { t("선택", "Select", "選択", "Elegir", "Choisir", "Selecionar", "Wählen", "Выбрать") }
    var boxSelectDone: String { t("완료", "Done", "完了", "Listo", "Terminé", "Concluir", "Fertig", "Готово") }
    func boxPickedCount(_ n: Int) -> String {
        t("\(n)마리 선택", n == 1 ? "1 selected" : "\(n) selected", "\(n)匹選択",
          n == 1 ? "1 elegido" : "\(n) elegidos", n == 1 ? "1 choisi" : "\(n) choisis",
          n == 1 ? "1 selecionado" : "\(n) selecionados", n == 1 ? "1 gewählt" : "\(n) gewählt",
          "Выбрано: \(n)")
    }
    func boxBulkReleaseConfirm(_ n: Int) -> String {
        t("\(n)마리를 내보내겠습니까? 되돌릴 수 없다.",
          n == 1 ? "Release 1 Pokémon? This can't be undone." : "Release \(n) Pokémon? This can't be undone.",
          "\(n)匹を逃がしますか？元に戻せません",
          n == 1 ? "¿Liberar 1 Pokémon? No se puede deshacer." : "¿Liberar \(n) Pokémon? No se puede deshacer.",
          n == 1 ? "Relâcher 1 Pokémon ? C'est irréversible." : "Relâcher \(n) Pokémon ? C'est irréversible.",
          n == 1 ? "Soltar 1 Pokémon? Não dá para desfazer." : "Soltar \(n) Pokémon? Não dá para desfazer.",
          n == 1 ? "1 Pokémon freilassen? Das lässt sich nicht rückgängig machen." : "\(n) Pokémon freilassen? Das lässt sich nicht rückgängig machen.",
          "Отпустить покемонов: \(n)? Это нельзя отменить.")
    }
    var partyEmptySlot: String { t("빈 칸", "Empty slot", "空きスロット", "Espacio vacío", "Emplacement vide", "Espaço vazio", "Leerer Platz", "Пустая ячейка") }
    func partyReleaseConfirm(_ name: String) -> String {
        t("\(KoreanParticle.object.attach(to: name)) 내보내겠습니까? 되돌릴 수 없다.",
          "Release \(name)? This can't be undone.",
          "\(name) を逃がしますか？元に戻せません。",
          "¿Liberar a \(name)? No se puede deshacer.",
          "Relâcher \(name) ? Irréversible.",
          "Soltar \(name)? Isso não pode ser desfeito.",
          "\(name) freilassen? Das lässt sich nicht rückgängig machen.",
          "Отпустить \(name)? Это нельзя отменить.")
    }

    // MARK: 무료 알 알림 (포켓몬 5마리를 내보낼 때마다, D17)
    var notifFreeEggTitle: String {
        t("🥚 알을 받았다!", "🥚 You got an egg!", "🥚 タマゴをもらいました！", "🥚 ¡Has recibido un huevo!",
          "🥚 Tu as reçu un œuf !", "🥚 Você ganhou um ovo!", "🥚 Du hast ein Ei erhalten!", "🥚 Вы получили яйцо!")
    }
    /// 플로팅 펫 말풍선에는 본문만 뜬다(`latestEvent.text`) — 그래서 본문이 "무엇을 받았는지"까지 말한다.
    var notifFreeEggBody: String {
        t("포켓몬 5마리를 내보내 알을 받았다!",
          "You released five Pokémon and got an egg!",
          "ポケモンを5匹逃がしてタマゴをもらいました！",
          "¡Has liberado cinco Pokémon y recibido un huevo!",
          "Tu as relâché cinq Pokémon et reçu un œuf !",
          "Você soltou cinco Pokémon e ganhou um ovo!",
          "Du hast fünf Pokémon freigelassen und ein Ei erhalten!",
          "Вы отпустили пятерых покемонов и получили яйцо!")
    }
}

// MARK: 진화 도구 (#65) — 상점·가방 문구. 도구 이름은 `EvolutionItem.displayName`(PokéAPI 공식 이름).
extension L {
    /// The official game text (nil gives our own text by kind of item), plus one sentence for the four
    /// items that only work at a certain time.
    func evolutionItemDescription(_ item: EvolutionItem, official: String? = nil) -> String {
        guard let condition = evolutionItemCondition(item) else { return official ?? evolutionItemKindDescription(item) }
        guard let official else { return condition }
        return official + (lang == .ja ? "" : " ") + condition
    }

    private func evolutionItemCondition(_ item: EvolutionItem) -> String? {
        switch item {
        case .peatBlock:
            t("보름달 밤에 링곰을 진화시킨다.",
              "It makes Ursaring evolve on a full-moon night.",
              "満月の夜にリングマを進化させる。",
              "Hace evolucionar a Ursaring en una noche de luna llena.",
              "Il fait évoluer Ursaring une nuit de pleine lune.",
              "Um bloco de turfa que faz Ursaring evoluir em uma noite de lua cheia.",
              "In einer Vollmondnacht entwickelt sich Ursaring damit.",
              "Брикет торфа, который заставляет Ursaring эволюционировать в полнолуние ночью.")
        case .ovalStone:
            t("대표 포켓몬이 지니고 낮에 레벨이 오르면 진화한다.",
              "If your representative Pokémon levels up during the day while holding it, it evolves.",
              "代表ポケモンが持って昼にレベルアップすると進化する。",
              "Si el Pokémon representante sube de nivel de día con este objeto, evoluciona.",
              "Si le Pokémon représentant monte de niveau le jour avec cet objet, il évolue.",
              "Se o Pokémon representante subir de nível de dia segurando este item, ele evolui.",
              "Steigt das Repräsentanten-Pokémon tagsüber ein Level auf, während es dieses Item trägt, entwickelt es sich.",
              "Если главный покемон держит этот предмет и повышает уровень днём, он эволюционирует.")
        case .razorClaw, .razorFang:
            t("대표 포켓몬이 지니고 밤에 레벨이 오르면 진화한다.",
              "If your representative Pokémon levels up during the night while holding it, it evolves.",
              "代表ポケモンが持って夜にレベルアップすると進化する。",
              "Si el Pokémon representante sube de nivel de noche con este objeto, evoluciona.",
              "Si le Pokémon représentant monte de niveau la nuit avec cet objet, il évolue.",
              "Se o Pokémon representante subir de nível à noite segurando este item, ele evolui.",
              "Steigt das Repräsentanten-Pokémon nachts ein Level auf, während es dieses Item trägt, entwickelt es sich.",
              "Если главный покемон держит этот предмет и повышает уровень ночью, он эволюционирует.")
        default: nil
        }
    }

    private func evolutionItemKindDescription(_ item: EvolutionItem) -> String {
        // The D67 items each name their own species; the official text replaces these when it loads.
        switch item {
        case .strawberrySweet:
            return t("마빌크에게 쓰면 마휘핑이 된다.",
              "Use it on Milcery to get Alcremie.",
              "マホミルに使うとマホイップに進化する。",
              "Úsalo en Milcery para que evolucione a Alcremie.",
              "Utilisé sur Crèmy, il le fait évoluer en Charmilly.",
              "Use em Milcery para que evolua para Alcremie.",
              "Auf Hokumil angewendet, entsteht Pokusan.",
              "Используйте на Milcery, чтобы получить Alcremie.")
        case .scrollOfDarkness:
            return t("치고마를 일격의 태세 우라오스로 진화시킨다.",
              "It evolves Kubfu into Single Strike Urshifu.",
              "ダクマをいちげきのかたのウーラオスに進化させる。",
              "Hace evolucionar a Kubfu en Urshifu Estilo Brusco.",
              "Il fait évoluer Wushours en Shifours Style Poing Final.",
              "Faz Kubfu evoluir para Urshifu de Golpe Decisivo.",
              "Entwickelt Dakuma zu Wulaosu im fokussierten Stil.",
              "Превращает Kubfu в Urshifu стиля одного удара.")
        case .scrollOfWaters:
            return t("치고마를 연격의 태세 우라오스로 진화시킨다.",
              "It evolves Kubfu into Rapid Strike Urshifu.",
              "ダクマをれんげきのかたのウーラオスに進化させる。",
              "Hace evolucionar a Kubfu en Urshifu Estilo Fluido.",
              "Il fait évoluer Wushours en Shifours Style Mille Poings.",
              "Faz Kubfu evoluir para Urshifu de Golpe Fluido.",
              "Entwickelt Dakuma zu Wulaosu im fließenden Stil.",
              "Превращает Kubfu в Urshifu стиля серии ударов.")
        default: break
        }
        switch item.role {
        case .use where item.isStone:
            return t("어느 특정 포켓몬을 진화시키는 이상한 돌.",
                     "A peculiar stone that can make certain species of Pokémon evolve.",
                     "ある特定のポケモンを進化させる不思議な石。",
                     "Una piedra peculiar que hace evolucionar a ciertas especies de Pokémon.",
                     "Une pierre étrange qui fait évoluer certaines espèces de Pokémon.",
                     "Uma pedra peculiar que faz certas espécies de Pokémon evoluírem.",
                     "Ein sonderbarer Stein, durch den sich bestimmte Pokémon entwickeln.",
                     "Странный камень, который заставляет некоторых покемонов эволюционировать.")
        case .use:
            return t("어느 특정 포켓몬을 진화시키는 도구.",
                     "An item that can make certain species of Pokémon evolve.",
                     "ある特定のポケモンを進化させる道具。",
                     "Un objeto que hace evolucionar a ciertas especies de Pokémon.",
                     "Un objet qui fait évoluer certaines espèces de Pokémon.",
                     "Um item que faz certas espécies de Pokémon evoluírem.",
                     "Ein Item, durch das sich bestimmte Pokémon entwickeln.",
                     "Предмет, который заставляет некоторых покемонов эволюционировать.")
        case .heldTrade:
            return t("지니게 하고 교환하면 어느 특정 포켓몬이 진화한다.",
                     "Certain Pokémon evolve when traded while holding it.",
                     "持たせて交換すると、ある特定のポケモンが進化します。",
                     "Ciertos Pokémon evolucionan si se intercambian llevándolo.",
                     "Certains Pokémon évoluent s'ils sont échangés en le tenant.",
                     "Certos Pokémon evoluem se forem trocados segurando-o.",
                     "Bestimmte Pokémon entwickeln sich, wenn sie ihn beim Tausch tragen.",
                     "Некоторые покемоны эволюционируют, если обменять их с этим предметом.")
        // The held level-up items are all covered by `evolutionItemCondition`.
        case .preventsEvolution, .heldLevelUp:
            return t("지닌 동안에는 진화하지 않게 되는 이상한 돌.",
                     "A Pokémon holding this peculiar stone is prevented from evolving.",
                     "持たせている間はポケモンが進化しなくなる不思議な石。",
                     "Una piedra peculiar que impide evolucionar al Pokémon que la lleve.",
                     "Une pierre étrange qui empêche d'évoluer le Pokémon qui la tient.",
                     "Uma pedra peculiar que impede de evoluir o Pokémon que a segurar.",
                     "Ein sonderbarer Stein, der ein Pokémon am Entwickeln hindert, solange es ihn trägt.",
                     "Странный камень: пока покемон держит его, он не эволюционирует.")
        }
    }
    var bagUseItem: String { t("쓰기", "Use", "使う", "Usar", "Utiliser", "Usar", "Benutzen", "Использовать") }
    var bagGiveItem: String { t("지니게 하기", "Give", "持たせる", "Dar", "Donner", "Entregar", "Geben", "Дать") }
    var bagPickUseTarget: String { t("누구에게 쓰겠습니까?", "Use on whom?", "誰に使いますか？", "¿En quién usarlo?", "Sur qui l'utiliser ?", "Usar em quem?", "Bei wem anwenden?", "Кому применить?") }
    var bagPickGiveTarget: String { t("누구에게 지니게 하겠습니까?", "Give to whom?", "誰に持たせますか？", "¿A quién dárselo?", "À qui le donner ?", "Dar a quem?", "Wem geben?", "Кому дать?") }
    func bagHeldBy(_ name: String) -> String {
        t("지닌 포켓몬: \(name)", "Held by \(name)", "持っているポケモン: \(name)", "Lo lleva: \(name)", "Porté par : \(name)", "Com: \(name)", "Getragen von: \(name)", "Держит: \(name)")
    }
    var bagTakeBack: String { t("회수", "Take back", "回収", "Recoger", "Reprendre", "Recolher", "Zurücknehmen", "Забрать") }
}

// MARK: 교환 화면 (#102)
extension L {
    var tradeTitle: String { t("교환", "Trade", "交換", "Intercambio", "Échange", "Troca", "Tausch", "Обмен") }
    var tradeSearching: String { t("근처에서 찾는 중…", "Looking nearby…", "近くを探しています…", "Buscando cerca…", "Recherche à proximité…", "Procurando por perto…", "Suche in der Nähe …", "Поиск поблизости…") }
    var tradeNoPeers: String { t("근처에 교환할 수 있는 Mac이 없다", "No Mac nearby to trade with", "近くに交換できるMacがありません", "No hay ningún Mac cerca para intercambiar", "Aucun Mac à proximité pour échanger", "Nenhum Mac por perto para trocar", "Kein Mac in der Nähe zum Tauschen", "Поблизости нет Mac для обмена") }
    var tradeNoPeersHint: String { t("두 Mac 모두 이 화면을 열어 두어야 한다.", "Both Macs need to have this screen open.", "両方のMacでこの画面を開いておく必要があります。", "Los dos Mac deben tener esta pantalla abierta.", "Les deux Mac doivent afficher cet écran.", "Os dois Macs precisam estar com esta tela aberta.", "Beide Macs müssen diesen Bildschirm geöffnet haben.", "На обоих Mac должен быть открыт этот экран.") }
    var tradeRequest: String { t("교환 요청", "Request", "交換を申し込む", "Solicitar", "Demander", "Solicitar", "Anfragen", "Запросить") }
    var tradeWaitingAccept: String { t("수락 기다리는 중…", "Waiting for reply…", "返事を待っています…", "Esperando respuesta…", "En attente de réponse…", "Aguardando resposta…", "Warte auf Antwort …", "Ожидание ответа…") }
    func tradeIncoming(_ name: String) -> String { t("교환 요청이 왔다: \(name)", "\(name) wants to trade", "\(name) から交換の申し込みがあります", "\(name) quiere intercambiar", "\(name) propose un échange", "\(name) quer trocar", "\(name) möchte tauschen", "\(name) предлагает обмен") }
    var tradeDecline: String { t("거절", "Decline", "断る", "Rechazar", "Refuser", "Recusar", "Ablehnen", "Отклонить") }
    var tradeAccept: String { t("수락", "Accept", "受ける", "Aceptar", "Accepter", "Aceitar", "Annehmen", "Принять") }
    var tradeDeclinedNotice: String { t("상대가 교환을 거절했다", "The other Mac declined the request", "相手が申し込みを断りました", "El otro Mac rechazó la solicitud", "L'autre Mac a refusé la demande", "O outro Mac recusou o pedido", "Der andere Mac hat die Anfrage abgelehnt", "Другой Mac отклонил запрос") }
    var tradeConnectionFailedNotice: String { t("연결하지 못했다. 두 Mac이 같은 네트워크에 있는지 확인할 것.", "Couldn't connect. Check that both Macs are on the same network.", "接続できませんでした。両方のMacが同じネットワークにあるか確認してください。", "No se pudo conectar. Comprueba que ambos Mac estén en la misma red.", "Connexion impossible. Vérifie que les deux Mac sont sur le même réseau.", "Não foi possível conectar. Verifique se os dois Macs estão na mesma rede.", "Verbindung fehlgeschlagen. Prüfe, ob beide Macs im selben Netzwerk sind.", "Не удалось подключиться. Проверьте, что оба Mac в одной сети.") }
    var tradeJournalNotice: String { t("끝나지 않은 교환이 있다. 같은 상대와 다시 연결하면 이어진다.", "A trade didn't finish. Reconnect to the same Mac to complete it.", "未完了の交換があります。同じ相手と再接続すると続きから完了します。", "Hay un intercambio sin terminar. Vuelve a conectar con el mismo Mac para completarlo.", "Un échange n'est pas terminé. Reconnecte-toi au même Mac pour le finir.", "Há uma troca inacabada. Reconecte ao mesmo Mac para concluí-la.", "Ein Tausch wurde nicht abgeschlossen. Verbinde dich erneut mit demselben Mac, um ihn abzuschließen.", "Обмен не завершён. Подключитесь к тому же Mac, чтобы завершить его.") }
    var tradeClearRecord: String { t("기록 지우기", "Clear record", "記録を消す", "Borrar registro", "Effacer l'enregistrement", "Apagar registro", "Eintrag löschen", "Стереть запись") }
    var tradeClearAsk: String { t("지우면 이 교환은 취소된다. 지우겠습니까?", "Clearing it counts this trade as cancelled. Clear it?", "消すとこの交換は取り消し扱いになります。消しますか？", "Al borrarlo, este intercambio se considera cancelado. ¿Borrar?", "L'effacer annule cet échange. L'effacer ?", "Ao apagar, esta troca será considerada cancelada. Apagar?", "Beim Löschen gilt dieser Tausch als abgebrochen. Löschen?", "После стирания этот обмен считается отменённым. Стереть?") }
    var tradeClearYes: String { t("지우기", "Clear", "消す", "Borrar", "Effacer", "Apagar", "Löschen", "Стереть") }
    func tradeWith(_ name: String) -> String { t("교환 상대: \(name)", "Trading with \(name)", "\(name) と交換", "Intercambio con \(name)", "Échange avec \(name)", "Troca com \(name)", "Tausch mit \(name)", "Обмен с \(name)") }
    var tradeMe: String { t("나", "Me", "自分", "Yo", "Moi", "Eu", "Ich", "Я") }
    var tradePickFromBox: String { t("박스에서 고르기", "Pick from your box", "ボックスから選んでください", "Elige de tu caja", "Choisis dans ta boîte", "Escolha da sua caixa", "Wähle aus deiner Box", "Выберите из бокса") }
    var tradeNotPicked: String { t("아직 고르지 않았다", "Hasn't picked yet", "まだ選んでいません", "Aún no ha elegido", "N'a pas encore choisi", "Ainda não escolheu", "Noch nichts gewählt", "Ещё не выбрано") }
    var tradeChoosing: String { t("고르는 중", "Choosing", "選択中", "Eligiendo", "Choisit", "Escolhendo", "Wählt", "Выбирает") }
    var tradeConfirmedMark: String { t("확인함", "Confirmed", "確認済み", "Confirmado", "Confirmé", "Confirmado", "Bestätigt", "Подтверждено") }
    var tradeNoHeldItem: String { t("지닌 물건 없음", "No held item", "持ち物なし", "Sin objeto", "Aucun objet", "Sem item", "Kein Item", "Нет предмета") }
    var tradePickCaption: String { t("박스에서 고르기", "Pick from box", "ボックスから選ぶ", "Elegir de la caja", "Choisir dans la boîte", "Escolher da caixa", "Aus Box wählen", "Выбор из бокса") }
    var tradePickPrompt: String { t("보낼 포켓몬 고르기", "Pick one to send", "送るポケモンを選んでください", "Elige uno para enviar", "Choisis-en un à envoyer", "Escolha um para enviar", "Wähle eines zum Senden", "Выберите, кого отправить") }
    var tradeWaitingTheirConfirm: String { t("상대의 확인을 기다리는 중…", "Waiting for them to confirm…", "相手の確認を待っています…", "Esperando su confirmación…", "En attente de sa confirmation…", "Aguardando a confirmação…", "Warte auf Bestätigung …", "Ждём подтверждения…") }
    var tradeConfirm: String { t("확인", "Confirm", "確認", "Confirmar", "Confirmer", "Confirmar", "Bestätigen", "Подтвердить") }
    var tradeUnconfirm: String { t("확인 취소", "Undo", "確認を取り消す", "Deshacer", "Annuler", "Desfazer", "Zurücknehmen", "Отменить") }
    var tradeTrading: String { t("교환 중…", "Trading…", "交換中…", "Intercambiando…", "Échange en cours…", "Trocando…", "Tausche …", "Обмен…") }

    func tradeReceivedTitle(_ name: String) -> String { t("\(KoreanParticle.object.attach(to: name)) 받았다!", "Received \(name)", "\(name) を受け取りました", "Recibiste a \(name)", "Tu as reçu \(name)", "Você recebeu \(name)", "\(name) erhalten", "Получен \(name)") }
    func tradeEvolvedTitle(_ name: String) -> String { t("\(KoreanParticle.direction.attach(to: name)) 진화했다!", "Evolved into \(name)!", "\(name) に進化しました！", "¡Evolucionó a \(name)!", "A évolué en \(name) !", "Evoluiu para \(name)!", "Hat sich zu \(name) entwickelt!", "Эволюционировал в \(name)!") }
    func tradeEvolvedDetail(_ name: String) -> String { t("\(KoreanParticle.subject.attach(to: name)) 교환으로 진화했다!", "\(name) evolved through the trade.", "\(name) は交換で進化しました。", "\(name) evolucionó por el intercambio.", "\(name) a évolué grâce à l'échange.", "\(name) evoluiu pela troca.", "\(name) hat sich durch den Tausch entwickelt.", "\(name) эволюционировал при обмене.") }
    func tradeEvolvedDetail(_ name: String, from: String) -> String { t("\(KoreanParticle.subject.attach(to: from)) \(KoreanParticle.direction.attach(to: name)) 진화했다!", "\(from) evolved into \(name).", "\(from)は\(name)に進化しました。", "\(from) evolucionó a \(name).", "\(from) a évolué en \(name).", "\(from) evoluiu para \(name).", "\(from) hat sich zu \(name) entwickelt.", "\(from) эволюционировал в \(name).") }
    var tradeCancelledTitle: String { t("교환이 취소됐다", "Trade cancelled", "交換は取り消されました", "Intercambio cancelado", "Échange annulé", "Troca cancelada", "Tausch abgebrochen", "Обмен отменён") }
    var tradeNothingChanged: String { t("내 박스는 그대로다.", "Your box is unchanged.", "ボックスはそのままです。", "Tu caja no ha cambiado.", "Ta boîte n'a pas changé.", "Sua caixa não mudou.", "Deine Box ist unverändert.", "Ваш бокс не изменился.") }
    var tradeInterruptedTitle: String { t("교환이 끝나지 않았다", "Trade not finished", "交換が完了していません", "Intercambio sin terminar", "Échange non terminé", "Troca não concluída", "Tausch nicht abgeschlossen", "Обмен не завершён") }
    var tradeInterruptedDetail: String { t("연결이 끊겼다. 같은 상대와 다시 연결하면 마무리된다.", "The connection dropped. Reconnect to the same Mac to finish.", "接続が切れました。同じ相手と再接続すると完了します。", "Se perdió la conexión. Vuelve a conectar con el mismo Mac para terminar.", "La connexion a été coupée. Reconnecte-toi au même Mac pour terminer.", "A conexão caiu. Reconecte ao mesmo Mac para concluir.", "Die Verbindung brach ab. Verbinde dich erneut mit demselben Mac, um abzuschließen.", "Соединение прервано. Подключитесь к тому же Mac, чтобы завершить.") }
    var tradeRecoveredTitle: String { t("중단된 교환을 마무리했다", "Finished the interrupted trade", "中断した交換を完了しました", "Intercambio interrumpido terminado", "Échange interrompu terminé", "Troca interrompida concluída", "Unterbrochener Tausch abgeschlossen", "Прерванный обмен завершён") }
    var tradeRecoveredDetail: String { t("받은 포켓몬이 박스에 들어갔다.", "What you received is now in your box.", "受け取ったポケモンがボックスに入りました。", "Lo que recibiste ya está en tu caja.", "Ce que tu as reçu est dans ta boîte.", "O que você recebeu está na sua caixa.", "Das Erhaltene liegt jetzt in deiner Box.", "Полученное теперь в вашем боксе.") }
    var tradeSettledTitle: String { t("교환 기록을 맞췄다", "Trade record checked", "交換の記録を確認しました", "Registro de intercambio revisado", "Enregistrement d'échange vérifié", "Registro de troca verificado", "Tauscheintrag abgeglichen", "Запись обмена сверена") }
    var tradeSettledDetail: String { t("바뀐 것이 없다.", "Nothing changed.", "何も変わりませんでした。", "No cambió nada.", "Rien n'a changé.", "Nada mudou.", "Es hat sich nichts geändert.", "Ничего не изменилось.") }

    func tradeCancelReason(_ reason: TradeCancelReason) -> String {
        switch reason {
        case .disconnected: t("연결이 끊겼거나 상대가 취소했다", "The connection dropped or the other side cancelled", "接続が切れたか、相手が取り消しました", "Se perdió la conexión o el otro lado canceló", "La connexion a été coupée ou l'autre a annulé", "A conexão caiu ou o outro lado cancelou", "Die Verbindung brach ab oder die Gegenseite hat abgebrochen", "Соединение прервано или другая сторона отменила")
        case .versionMismatch: t("상대 앱의 버전이 달라 교환할 수 없다", "The other app is a different version", "相手のアプリのバージョンが異なります", "La otra app es de otra versión", "L'autre appli est d'une version différente", "O outro app é de outra versão", "Die andere App hat eine andere Version", "У другого приложения другая версия")
        case .protocolViolation: t("통신 오류가 발생했다", "A communication error occurred", "通信エラーが発生しました", "Ocurrió un error de comunicación", "Une erreur de communication est survenue", "Ocorreu um erro de comunicação", "Ein Kommunikationsfehler ist aufgetreten", "Произошла ошибка связи")
        case .cancelledByUser: t("교환을 취소했다", "You cancelled the trade", "交換を取り消しました", "Cancelaste el intercambio", "Tu as annulé l'échange", "Você cancelou a troca", "Du hast den Tausch abgebrochen", "Вы отменили обмен")
        case .offerGone: t("내놓은 포켓몬이 박스에 없다", "The offered Pokémon left the box", "出したポケモンがボックスから消えました", "El Pokémon ofrecido ya no está en la caja", "Le Pokémon proposé n'est plus dans la boîte", "O Pokémon oferecido saiu da caixa", "Das angebotene Pokémon ist nicht mehr in der Box", "Предложенного покемона больше нет в боксе")
        case .rejected(let side, let why): tradeRejection(side, why)
        }
    }

    private func tradeRejection(_ side: TradeSide, _ why: TradeRejection) -> String {
        switch (side, why) {
        case (.partner, .boxFull): t("상대의 박스가 가득 찼다", "The other box is full", "相手のボックスがいっぱいです", "La caja del otro está llena", "La boîte de l'autre est pleine", "A caixa do outro está cheia", "Die Box der Gegenseite ist voll", "Бокс другой стороны заполнен")
        case (.me, .boxFull): t("내 박스가 가득 찼다", "Your box is full", "自分のボックスがいっぱいです", "Tu caja está llena", "Ta boîte est pleine", "Sua caixa está cheia", "Deine Box ist voll", "Ваш бокс заполнен")
        case (.partner, .duplicateID): t("상대가 이미 가진 포켓몬이라 받을 수 없다", "The other side already has that Pokémon", "相手がすでに持っているポケモンです", "El otro ya tiene ese Pokémon", "L'autre a déjà ce Pokémon", "O outro já tem esse Pokémon", "Die Gegenseite hat dieses Pokémon bereits", "У другой стороны уже есть этот покемон")
        case (.me, .duplicateID): t("이미 가진 포켓몬이라 받을 수 없다", "You already have that Pokémon", "すでに持っているポケモンです", "Ya tienes ese Pokémon", "Tu as déjà ce Pokémon", "Você já tem esse Pokémon", "Du hast dieses Pokémon bereits", "Этот покемон у вас уже есть")
        case (.partner, .lineUnavailable): t("상대가 이 포켓몬의 정보를 불러오지 못했다", "The other side couldn't load this Pokémon's data", "相手がこのポケモンのデータを読み込めませんでした", "El otro no pudo cargar los datos de este Pokémon", "L'autre n'a pas pu charger les données de ce Pokémon", "O outro não conseguiu carregar os dados deste Pokémon", "Die Gegenseite konnte die Daten dieses Pokémon nicht laden", "Другая сторона не смогла загрузить данные покемона")
        case (.me, .lineUnavailable): t("이 포켓몬의 정보를 불러오지 못했다. 네트워크를 확인할 것.", "Couldn't load this Pokémon's data. Check your network", "このポケモンのデータを読み込めませんでした。ネットワークを確認してください", "No se pudieron cargar los datos de este Pokémon. Revisa tu red", "Impossible de charger les données de ce Pokémon. Vérifie ton réseau", "Não foi possível carregar os dados deste Pokémon. Verifique sua rede", "Die Daten dieses Pokémon konnten nicht geladen werden. Prüfe dein Netzwerk", "Не удалось загрузить данные покемона. Проверьте сеть")
        case (.partner, _): t("상대가 받을 수 없는 포켓몬이다", "The other side can't accept that Pokémon", "相手が受け取れないポケモンです", "El otro no puede aceptar ese Pokémon", "L'autre ne peut pas accepter ce Pokémon", "O outro não pode aceitar esse Pokémon", "Die Gegenseite kann dieses Pokémon nicht annehmen", "Другая сторона не может принять этого покемона")
        case (.me, _): t("받을 수 없는 포켓몬이다", "That Pokémon can't be received", "受け取れないポケモンです", "No se puede recibir ese Pokémon", "Ce Pokémon ne peut pas être reçu", "Esse Pokémon não pode ser recebido", "Dieses Pokémon kann nicht angenommen werden", "Этого покемона нельзя принять")
        }
    }

    var localNetworkDeniedNotice: String { t("로컬 네트워크 접근이 꺼져 있어 근처 Mac을 찾을 수 없다", "Local network access is off, so nearby Macs can't be found", "ローカルネットワークへのアクセスがオフのため、近くのMacを探せません", "El acceso a la red local está desactivado, así que no se pueden encontrar Mac cercanos", "L'accès au réseau local est désactivé : impossible de trouver des Mac à proximité", "O acesso à rede local está desativado, então não é possível encontrar Macs por perto", "Der Zugriff auf das lokale Netzwerk ist aus, daher können keine Macs in der Nähe gefunden werden", "Доступ к локальной сети выключен, поэтому найти Mac поблизости нельзя") }
    var localNetworkOpenSettings: String { t("설정 열기", "Open Settings", "設定を開く", "Abrir Ajustes", "Ouvrir les réglages", "Abrir Ajustes", "Einstellungen öffnen", "Открыть настройки") }
}

// MARK: held-item window (#153, D66)
extension L {
    var partyItem: String { t("지닌 도구", "Held item", "持ち物", "Objeto equipado", "Objet tenu", "Item segurado", "Getragenes Item", "Предмет покемона") }
    var heldGive: String { t("도구 지니게 하기", "Give an item", "道具を持たせる", "Dar un objeto", "Donner un objet", "Dar um item", "Item geben", "Дать предмет") }
    var heldGiveAnother: String { t("다른 도구 지니게 하기", "Give another item", "他の道具を持たせる", "Dar otro objeto", "Donner un autre objet", "Dar outro item", "Anderes Item geben", "Дать другой предмет") }
    var heldNothingToGive: String { t("지니게 할 도구가 가방에 없다.", "Nothing in the bag it can hold.", "持たせられる道具がバッグにない。", "No hay nada en la mochila que pueda llevar.", "Rien dans le sac qu'il puisse tenir.", "Não há nada na mochila que ele possa segurar.", "Nichts im Beutel, das es tragen kann.", "В сумке нет подходящих предметов.") }
    func heldStoneDetail(primal: Bool) -> String {
        primal ? t("지닌 동안 원시회귀할 수 있는 구슬이다.", "It can undergo Primal Reversion while holding this orb.", "持たせている間、ゲンシカイキできる珠。", "Permite la regresión primigenia mientras lo lleva.", "Permet le Retour Primal tant qu'il la tient.", "Permite a Reversão Primitiva enquanto o segura.", "Ermöglicht die Protomorphose, solange es ihn trägt.", "Пока покемон держит его, возможно первичное возрождение.")
               : t("지닌 동안 메가진화할 수 있는 돌이다.", "It can Mega Evolve while holding this stone.", "持たせている間、メガシンカできる石。", "Permite megaevolucionar mientras la lleva.", "Permet la méga-évolution tant qu'il la tient.", "Permite megaevoluir enquanto a segura.", "Ermöglicht die Mega-Entwicklung, solange es ihn trägt.", "Пока покемон держит его, возможна мега-эволюция.")
    }
    var maxSoupFeed: String { t("먹이기", "Feed", "食べさせる", "Alimentar", "Nourrir", "Alimentar", "Füttern", "Скормить") }
    var maxSoupNote: String { t("상점에서 다이스프를 사면 먹일 수 있다.", "Buy a Max Soup in the shop to feed it.", "ショップでダイスープを買うと食べさせられる。", "Compra una Maxisopa en la tienda para dársela.", "Achetez une Maxi Soupe en boutique pour le nourrir.", "Compre uma Maxissopa na loja para dar a ele.", "Kaufe im Shop eine Dyna-Suppe, um es zu füttern.", "Купите Макс-суп в магазине, чтобы накормить.") }
}
