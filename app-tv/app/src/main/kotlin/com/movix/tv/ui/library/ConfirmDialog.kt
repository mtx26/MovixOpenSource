package com.movix.tv.ui.library

import androidx.compose.foundation.background
import androidx.compose.foundation.layout.Arrangement
import androidx.compose.foundation.layout.Box
import androidx.compose.foundation.layout.Column
import androidx.compose.foundation.layout.Row
import androidx.compose.foundation.layout.Spacer
import androidx.compose.foundation.layout.fillMaxSize
import androidx.compose.foundation.layout.height
import androidx.compose.foundation.layout.padding
import androidx.compose.foundation.layout.width
import androidx.compose.foundation.shape.RoundedCornerShape
import androidx.compose.runtime.Composable
import androidx.compose.runtime.LaunchedEffect
import androidx.compose.runtime.remember
import androidx.compose.runtime.withFrameNanos
import androidx.compose.ui.Alignment
import androidx.compose.ui.Modifier
import androidx.compose.ui.focus.FocusRequester
import androidx.compose.ui.focus.focusRequester
import androidx.compose.ui.res.stringResource
import androidx.compose.ui.unit.dp
import androidx.compose.ui.unit.sp
import androidx.compose.ui.window.Dialog
import androidx.compose.ui.window.DialogProperties
import androidx.tv.material3.Text
import com.movix.tv.R
import com.movix.tv.ui.components.PillButton
import com.movix.tv.ui.profiles.tryFocus
import com.movix.tv.ui.theme.MovixColors
import com.movix.tv.ui.theme.MovixType

/** Fenêtre plein écran : elle garde le focus, et le rend à l'écran du dessous en se fermant. */
@Composable
private fun ListDialog(onClose: () -> Unit, alpha: Float, content: @Composable () -> Unit) {
    Dialog(onClose, DialogProperties(usePlatformDefaultWidth = false, decorFitsSystemWindows = false)) {
        Box(Modifier.fillMaxSize().background(MovixColors.Ink.copy(alpha = alpha)), contentAlignment = Alignment.Center) { content() }
    }
}

@Composable
private fun FocusOnOpen(requester: FocusRequester) = LaunchedEffect(Unit) {
    var tries = 0
    while (!requester.tryFocus() && tries++ < 10) withFrameNanos { }
}


/** Le focus arrive sur « Annuler » : un double appui ne confirme rien. */
@Composable
internal fun ConfirmDialog(title: String, body: String, action: String, onClose: () -> Unit, onConfirm: () -> Unit) {
    val cancel = remember { FocusRequester() }
    ListPanel(title, onClose) {
        Text(body, style = MovixType.Body)
        Spacer(Modifier.height(18.dp))
        Row(horizontalArrangement = Arrangement.spacedBy(10.dp)) {
            PillButton(stringResource(R.string.list_cancel), onClose, Modifier.focusRequester(cancel))
            PillButton(action, { onConfirm(); onClose() })
        }
    }
    FocusOnOpen(cancel)
}

@Composable
private fun ListPanel(title: String, onClose: () -> Unit, content: @Composable () -> Unit) = ListDialog(onClose, alpha = 0.8f) {
    Column(Modifier.width(520.dp).background(MovixColors.Panel, RoundedCornerShape(14.dp)).padding(28.dp)) {
        Text(title, style = MovixType.Panel.copy(fontSize = 22.sp))
        Spacer(Modifier.height(16.dp))
        content()
    }
}

