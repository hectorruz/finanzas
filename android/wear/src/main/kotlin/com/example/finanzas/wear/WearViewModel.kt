package com.example.finanzas.wear

import android.app.Application
import androidx.lifecycle.AndroidViewModel
import androidx.lifecycle.viewModelScope
import kotlinx.coroutines.flow.StateFlow
import kotlinx.coroutines.launch

class WearViewModel(application: Application) : AndroidViewModel(application) {
    private val repository = WearRepository(application.applicationContext)
    val state: StateFlow<WearUiState> = repository.state

    init {
        viewModelScope.launch { repository.start() }
    }

    fun setHideAmounts(hidden: Boolean) {
        viewModelScope.launch { repository.setHideAmounts(hidden) }
    }

    fun refresh() {
        viewModelScope.launch { repository.refresh() }
    }

    fun submit(operation: CommandOperation, draft: WearDraft) {
        viewModelScope.launch { repository.enqueue(operation, draft) }
    }

    fun clearMessage() = repository.clearMessage()

    override fun onCleared() {
        repository.close()
        super.onCleared()
    }
}
