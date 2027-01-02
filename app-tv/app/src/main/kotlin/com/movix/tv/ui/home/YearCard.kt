package com.movix.tv.ui.home

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.fillMaxWidth
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.offset
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.requiredSize
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.draw.clip
import androidx.compose.ui.focus.onFocusChanged
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.data.local.TvKeys
import com.movix.tv.data.tmdb.TmdbImage
import com.movix.tv.ui.components.MovixIcons
import com.movix.tv.ui.components.PillButton
import com.movix.tv.ui.components.TmdbImage
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType
import java.time.LocalDate

/** Année dont la carte a été fermée, même clé que le site. */
internal const val YEAR_CARD_KEY = "wrapped_home_banner_closed"
/** Clés de focus (`lastKey`) de ses boutons. */
internal const val YEAR_PREFIX = "year|"
internal val YearCardHeight = 124.dp

/** Année annoncée par la carte, ou `null` : en décembre, pour un compte sans limite d'âge. Même règle que `wrappedHomeBannerYear`. */
internal fun announcedYear(today: LocalDate, values: Map<String, String>, account: Boolean, ageLimit: Int?): Int? =
    today.year.takeIf { account && ageLimit == 0 && today.monthValue == 12 && values[TvKeys.DATA_COLLECTION] != "false" && values[YEAR_CARD_KEY] != "$it" }

/** « Ton année sur Movix est prête », au-dessus de « Reprendre ». [at] : focus de chaque bouton. */
@Composable
internal fun YearCard(year: Int, posters: List<String>, at: (String) -> Modifier, onFocus: (String) -> Unit, onOpen: () -> Unit, onHide: () -> Unit) {
    fun button(key: String) = at(key).onFocusChanged { if (it.isFocused) onFocus(key) }
    Row(
        Modifier.padding(start = ContentStart, end = 48.dp, top = 8.dp, bottom = 8.dp).fillMaxWidth().height(YearCardHeight)
            .clip(RoundedCornerShape(14.dp)).background(MovixColors.Panel).padding(horizontal = 24.dp),
        horizontalArrangement = Arrangement.spacedBy(12.dp),
        verticalAlignment = Alignment.CenterVertically,
    ) {
        Column(Modifier.weight(1f)) {
            Text(stringResource(R.string.year_card_kicker, year), style = MovixType.Kicker)
            Text(stringResource(R.string.year_card_title), style = MovixType.Panel.copy(fontSize = 19.sp, lineHeight = 23.sp), maxLines = 1, modifier = Modifier.padding(top = 3.dp, bottom = 2.dp))
            Text(stringResource(R.string.year_card_body), style = MovixType.Meta, maxLines = 1)
            Row(Modifier.padding(top = 10.dp), horizontalArrangement = Arrangement.spacedBy(10.dp)) {
                PillButton(stringResource(R.string.year_card_open), onOpen, button("${YEAR_PREFIX}open"), icon = MovixIcons.Play)
                PillButton(stringResource(R.string.year_card_close), onHide, button("${YEAR_PREFIX}close"), icon = MovixIcons.Close)
            }
        }
        // Plus hautes que la carte, et décalées : elles dépassent en haut et en bas.
        posters.zip(listOf(14.dp, 0.dp, 21.dp)).forEach { (path, down) ->
            TmdbImage(TmdbImage.poster(path), 92.dp, 138.dp, Modifier.offset(y = down).requiredSize(92.dp, 138.dp).clip(RoundedCornerShape(8.dp)))
        }
    }
}
