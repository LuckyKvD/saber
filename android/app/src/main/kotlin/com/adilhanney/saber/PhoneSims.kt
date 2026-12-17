package com.adilhanney.saber

import android.content.Context
import android.net.Uri
import android.os.Bundle
import android.telecom.PhoneAccount
import android.telecom.PhoneAccountHandle
import android.telecom.TelecomManager

/** SIM-Karten (Telefon-Konten) für Wählen, Mailbox und Anrufliste. Ohne Berechtigung: leere Liste. */
object PhoneSims {
    fun handles(ctx: Context): List<PhoneAccountHandle> = try {
        ctx.getSystemService(TelecomManager::class.java).callCapablePhoneAccounts
    } catch (_: Throwable) {
        emptyList()
    }

    fun labelOf(ctx: Context, h: PhoneAccountHandle): String = try {
        ctx.getSystemService(TelecomManager::class.java).getPhoneAccount(h)?.label?.toString() ?: "SIM"
    } catch (_: Throwable) {
        "SIM"
    }

    /** Für Flutter: je SIM Kennung und Name. */
    fun list(ctx: Context): List<Map<String, String>> =
        handles(ctx).map { mapOf("id" to it.id, "label" to labelOf(ctx, it)) }

    fun find(ctx: Context, id: String?): PhoneAccountHandle? =
        if (id.isNullOrBlank()) null else handles(ctx).firstOrNull { it.id == id }

    /** Name der SIM zu einer Kennung aus dem Anrufprotokoll, sonst null (z. B. SIM nicht mehr eingelegt). */
    fun labelForId(ctx: Context, id: String?): String? {
        val h = find(ctx, id) ?: return null
        return labelOf(ctx, h)
    }

    fun place(ctx: Context, uri: Uri, simId: String?): Boolean = try {
        val extras = Bundle()
        find(ctx, simId)?.let { extras.putParcelable(TelecomManager.EXTRA_PHONE_ACCOUNT_HANDLE, it) }
        ctx.getSystemService(TelecomManager::class.java).placeCall(uri, extras)
        true
    } catch (_: Throwable) {
        false
    }

    fun call(ctx: Context, number: String, simId: String?): Boolean =
        place(ctx, Uri.fromParts(PhoneAccount.SCHEME_TEL, number, null), simId)

    /** Mailbox der gewählten SIM anrufen (Anbieter-Mailbox, kein Abspielen in Feder). */
    fun voicemail(ctx: Context, simId: String?): Boolean =
        place(ctx, Uri.fromParts(PhoneAccount.SCHEME_VOICEMAIL, "", null), simId)
}
