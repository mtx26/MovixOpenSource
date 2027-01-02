import SwiftUI

/// Mots du questionnaire de `Suggestions`, les mêmes sur la télé et l'iPhone.
enum SuggestionNames {
    /// Une question par rang, dans l'ordre de `Suggestions.questions`.
    static let titles: [LocalizedStringKey] = [
        "Quelle est ton humeur ?", "Avec qui regardes-tu ?", "Quels genres t'attirent ?", "Quelle durée préfères-tu ?",
        "De quelle époque ?", "Qu'est-ce que tu cherches ?",
    ]
    static let labels: [String: LocalizedStringKey] = [
        "mood_happy": "Joyeux", "mood_sad": "Mélancolique", "mood_relaxed": "Détendu", "mood_excited": "Excité",
        "company_alone": "Seul(e)", "company_partner": "En couple", "company_friends": "Entre amis", "company_family": "En famille",
        "duration_any": "Peu importe", "duration_short": "Court (moins d'1 h 30)", "duration_medium": "Moyen (1 h 30 à 2 h)",
        "duration_long": "Long (plus de 2 h)", "duration_series": "Série",
        "era_recent": "Très récent (depuis 2020)", "era_modern": "Moderne (années 2010)", "era_2000s": "Années 2000", "era_90s": "Années 90",
        "era_80s": "Années 80", "era_classic": "Classique (avant 1980)", "era_any": "Peu importe l'époque",
        "intention_learn": "Apprendre quelque chose", "intention_escape": "M'évader", "intention_laugh": "Rire", "intention_netflix": "Me détendre",
    ]
    static let emojis = ["mood": ["😄", "😢", "😌", "🤩"], "company": ["🧘", "💑", "👥", "👨‍👩‍👧"], "intention": ["📚", "🌍", "😂", "🛋️"]]

    static func label(_ question: Suggestions.Question, _ option: Suggestions.Option) -> LocalizedStringKey {
        labels["\(question.id)_\(option.value)"] ?? LocalizedStringKey(option.value)
    }
}
