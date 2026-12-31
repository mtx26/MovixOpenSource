package com.movix.tv.ui.explore

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.movix.tv.R
import com.movix.tv.data.model.MediaItem

@Composable
fun RequestsScreen(onOpen: (MediaItem) -> Unit, modifier: Modifier = Modifier) = Column(modifier) { PageTitle(stringResource(R.string.requests_title)) }
