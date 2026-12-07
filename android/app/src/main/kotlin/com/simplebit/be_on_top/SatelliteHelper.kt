import android.Manifest
import android.location.GnssStatus
import android.location.LocationManager
import android.content.Context
import android.content.pm.PackageManager
import androidx.core.app.ActivityCompat

class SatelliteHelper(private val context: Context) {

    var used: Int = 0
        get() = field  // Custom getter (optional)
        set(value) {  // Custom setter
            field = value // Convert value to uppercase before setting
        }

    var total: Int = 0
        get() = field  // Custom getter (optional)
        set(value) {  // Custom setter
            field = value // Convert value to uppercase before setting
        }



    private val locationManager = context.getSystemService(Context.LOCATION_SERVICE) as LocationManager
    private val gnssCallback = object : GnssStatus.Callback() {
        override fun onSatelliteStatusChanged(status: GnssStatus) {
            used = 0
            total = status.satelliteCount

            for (i in 0 until status.satelliteCount) {
                if (status.usedInFix(i)) {
                    used++;
                }
            }
        }
    }

    fun startListening() {
        if (ActivityCompat.checkSelfPermission(context, Manifest.permission.ACCESS_FINE_LOCATION)
            == PackageManager.PERMISSION_GRANTED) {

            locationManager.registerGnssStatusCallback(gnssCallback, null)
        }
    }

    fun stopListening() {
        locationManager.unregisterGnssStatusCallback(gnssCallback)
    }
}