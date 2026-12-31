package com.movix.tv.ui.explore

import androidx.compose.foundation.layout.Column
import androidx.compose.runtime.Composable
import androidx.compose.ui.Modifier
import androidx.compose.ui.res.stringResource
import com.movix.tv.R

@Composable
fun SharedListsScreen(modifier: Modifier = Modifier) = Column(modifier) { PageTitle(stringResource(R.string.shared_title)) }
