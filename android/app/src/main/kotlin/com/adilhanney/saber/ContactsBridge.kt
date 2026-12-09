package com.adilhanney.saber

import android.Manifest
import android.app.Activity
import android.content.ContentUris
import android.content.pm.PackageManager
import android.provider.ContactsContract
import android.provider.ContactsContract.CommonDataKinds.Email
import android.provider.ContactsContract.CommonDataKinds.Event
import android.provider.ContactsContract.CommonDataKinds.Note
import android.provider.ContactsContract.CommonDataKinds.StructuredPostal
import android.provider.ContactsContract.CommonDataKinds.Website
import android.provider.ContactsContract.CommonDataKinds.GroupMembership
import android.provider.ContactsContract.CommonDataKinds.Organization
import android.provider.ContactsContract.CommonDataKinds.Phone
import android.provider.ContactsContract.CommonDataKinds.Photo
import android.provider.ContactsContract.CommonDataKinds.StructuredName
import io.flutter.embedding.engine.FlutterEngine
import io.flutter.plugin.common.MethodChannel
import org.json.JSONArray
import org.json.JSONObject

/**
 * Feder liest die Kontakte des Android-Telefonbuchs (alle Konten: Google, Samsung, Nextcloud über
 * DAVx5, nur Gerät), damit sie mit dem Nextcloud-Adressbuch verglichen werden können.
 * Löschen geht nur gezielt je Google-/Samsung-Konto (siehe delete).
 */
class ContactsBridge(private val activity: Activity) {
    private fun granted() =
        activity.checkSelfPermission(Manifest.permission.READ_CONTACTS) == PackageManager.PERMISSION_GRANTED

    private fun canWrite() =
        activity.checkSelfPermission(Manifest.permission.WRITE_CONTACTS) == PackageManager.PERMISSION_GRANTED

    /** Nur diese Kontotypen darf Feder löschen: Google und Samsung. Nextcloud (DAVx5) und „nur Gerät“ nie. */
    private val deletableTypes = setOf("com.google", "com.osp.app.signin", "com.samsung.android.mobileservice")

    /**
     * Löscht Einzelkontakte, aber nur, wenn jeder einzelne zum angegebenen Konto (Typ und Name) gehört
     * und der Typ löschbar ist. Alles andere wird übersprungen. Gibt die Zahl der gelöschten zurück.
     */
    private fun delete(ids: List<Long>, type: String, account: String): Int {
        if (type.lowercase() !in deletableTypes) throw IllegalArgumentException("Kontotyp nicht löschbar")
        val cr = activity.contentResolver
        var n = 0
        for (id in ids) {
            val uri = ContentUris.withAppendedId(ContactsContract.RawContacts.CONTENT_URI, id)
            var ok = false
            cr.query(
                uri,
                arrayOf(ContactsContract.RawContacts.ACCOUNT_TYPE, ContactsContract.RawContacts.ACCOUNT_NAME),
                null, null, null
            )?.use { if (it.moveToFirst()) ok = (it.getString(0) ?: "") == type && (it.getString(1) ?: "") == account }
            if (ok) n += cr.delete(uri, null, null)
        }
        return n
    }

    /** Alle nicht gelöschten Einzelkontakte (RawContacts) mit Konto, Name, Nummern, E-Mails, Gruppen. */
    private fun read(): String {
        val cr = activity.contentResolver
        val byId = LinkedHashMap<Long, JSONObject>()
        cr.query(
            ContactsContract.RawContacts.CONTENT_URI,
            arrayOf(
                ContactsContract.RawContacts._ID,
                ContactsContract.RawContacts.ACCOUNT_NAME,
                ContactsContract.RawContacts.ACCOUNT_TYPE,
            ),
            "${ContactsContract.RawContacts.DELETED}=0", null, null
        )?.use {
            while (it.moveToNext()) {
                byId[it.getLong(0)] = JSONObject().apply {
                    put("id", it.getLong(0))
                    put("acc", it.getString(1) ?: "")
                    put("type", it.getString(2) ?: "")
                    put("name", "")
                    put("first", "")
                    put("last", "")
                    put("org", "")
                    put("phones", JSONArray())
                    put("emails", JSONArray())
                    put("groups", JSONArray())
                    put("photo", false)
                    put("note", "")
                    put("bday", "")
                    put("adr", JSONArray())
                    put("urls", JSONArray())
                }
            }
        }
        val groupTitle = HashMap<Long, String>()
        cr.query(
            ContactsContract.Groups.CONTENT_URI,
            arrayOf(ContactsContract.Groups._ID, ContactsContract.Groups.TITLE),
            "${ContactsContract.Groups.DELETED}=0", null, null
        )?.use {
            while (it.moveToNext()) groupTitle[it.getLong(0)] = it.getString(1) ?: ""
        }
        cr.query(
            ContactsContract.Data.CONTENT_URI,
            arrayOf(
                ContactsContract.Data.RAW_CONTACT_ID,
                ContactsContract.Data.MIMETYPE,
                ContactsContract.Data.DATA1,
                ContactsContract.Data.DATA2,
                ContactsContract.Data.DATA3,
                ContactsContract.Data.DATA14,
                ContactsContract.Data.DATA4,
                ContactsContract.Data.DATA7,
                ContactsContract.Data.DATA8,
                ContactsContract.Data.DATA9,
                ContactsContract.Data.DATA10,
            ),
            null, null, null
        )?.use {
            while (it.moveToNext()) {
                val o = byId[it.getLong(0)] ?: continue
                val d1 = it.getString(2) ?: ""
                when (it.getString(1)) {
                    StructuredName.CONTENT_ITEM_TYPE -> {
                        o.put("name", d1)
                        o.put("first", it.getString(3) ?: "")
                        o.put("last", it.getString(4) ?: "")
                    }
                    Organization.CONTENT_ITEM_TYPE -> if (d1.isNotEmpty()) o.put("org", d1)
                    Phone.CONTENT_ITEM_TYPE -> if (d1.isNotEmpty()) {
                        o.getJSONArray("phones").put(JSONArray().put(it.getInt(3)).put(d1))
                    }
                    Email.CONTENT_ITEM_TYPE -> if (d1.isNotEmpty()) o.getJSONArray("emails").put(d1)
                    GroupMembership.CONTENT_ITEM_TYPE -> {
                        val t = groupTitle[d1.toLongOrNull() ?: -1L]
                        if (!t.isNullOrEmpty()) o.getJSONArray("groups").put(t)
                    }
                    Photo.CONTENT_ITEM_TYPE -> if (!it.isNull(5)) o.put("photo", true)
                    Note.CONTENT_ITEM_TYPE -> if (d1.isNotEmpty() && o.getString("note").isEmpty()) o.put("note", d1)
                    Event.CONTENT_ITEM_TYPE -> if (it.getInt(3) == Event.TYPE_BIRTHDAY && d1.isNotEmpty() && o.getString("bday").isEmpty()) o.put("bday", d1)
                    Website.CONTENT_ITEM_TYPE -> if (d1.isNotEmpty()) o.getJSONArray("urls").put(d1)
                    StructuredPostal.CONTENT_ITEM_TYPE -> {
                        val street = it.getString(6) ?: ""
                        val city = it.getString(7) ?: ""
                        val region = it.getString(8) ?: ""
                        val zip = it.getString(9) ?: ""
                        val country = it.getString(10) ?: ""
                        if (street.isNotEmpty() || city.isNotEmpty() || zip.isNotEmpty() || country.isNotEmpty()) {
                            o.getJSONArray("adr").put(JSONArray().put(it.getInt(3)).put(street).put(city).put(region).put(zip).put(country))
                        } else if (d1.isNotEmpty()) {
                            o.getJSONArray("adr").put(JSONArray().put(it.getInt(3)).put(d1).put("").put("").put("").put(""))
                        }
                    }
                }
            }
        }
        return JSONArray(byId.values.toList()).toString()
    }

    /** Das Foto eines Einzelkontakts: groß, wenn vorhanden, sonst die kleine Fassung; null ohne Foto. */
    private fun photo(rawId: Long): ByteArray? {
        val cr = activity.contentResolver
        var fileId = -1L
        var blob: ByteArray? = null
        cr.query(
            ContactsContract.Data.CONTENT_URI,
            arrayOf(ContactsContract.Data.DATA14, ContactsContract.Data.DATA15),
            "${ContactsContract.Data.RAW_CONTACT_ID}=? AND ${ContactsContract.Data.MIMETYPE}=?",
            arrayOf(rawId.toString(), Photo.CONTENT_ITEM_TYPE), null
        )?.use {
            if (it.moveToFirst()) {
                if (!it.isNull(0)) fileId = it.getLong(0)
                blob = it.getBlob(1)
            }
        }
        if (fileId >= 0) {
            try {
                val uri = ContentUris.withAppendedId(ContactsContract.DisplayPhoto.CONTENT_URI, fileId)
                cr.openAssetFileDescriptor(uri, "r")?.use { afd -> afd.createInputStream().use { s -> return s.readBytes() } }
            } catch (e: Exception) {
                // dann die kleine Fassung
            }
        }
        return blob
    }

    fun register(engine: FlutterEngine) {
        MethodChannel(engine.dartExecutor.binaryMessenger, "de.luckykvd.feder/contacts")
            .setMethodCallHandler { call, result ->
                if (!granted()) {
                    result.error("denied", "Kontakte-Erlaubnis fehlt", null)
                    return@setMethodCallHandler
                }
                when (call.method) {
                    "read" -> Thread {
                        try {
                            val json = read()
                            activity.runOnUiThread { result.success(json) }
                        } catch (e: Throwable) {
                            activity.runOnUiThread { result.error("failed", e.message, null) }
                        }
                    }.start()
                    "photo" -> {
                        val id = (call.argument<Number>("id") ?: 0).toLong()
                        Thread {
                            try {
                                val bytes = photo(id)
                                activity.runOnUiThread { result.success(bytes) }
                            } catch (e: Throwable) {
                                activity.runOnUiThread { result.error("failed", e.message, null) }
                            }
                        }.start()
                    }
                    "delete" -> {
                        if (!canWrite()) {
                            result.error("nowrite", "Schreib-Erlaubnis für Kontakte fehlt", null)
                            return@setMethodCallHandler
                        }
                        val ids = (call.argument<List<Number>>("ids") ?: emptyList()).map { it.toLong() }
                        val type = call.argument<String>("type") ?: ""
                        val account = call.argument<String>("account") ?: ""
                        Thread {
                            try {
                                val n = delete(ids, type, account)
                                activity.runOnUiThread { result.success(n) }
                            } catch (e: Throwable) {
                                activity.runOnUiThread { result.error("failed", e.message, null) }
                            }
                        }.start()
                    }
                    else -> result.notImplemented()
                }
            }
    }
}
