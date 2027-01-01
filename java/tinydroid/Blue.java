package tinydroid;

import android.bluetooth.BluetoothDevice;
import android.bluetooth.IBluetooth;
import android.bluetooth.IBluetoothManager;
import android.bluetooth.IBluetoothManagerCallback;
import android.bluetooth.OobData;
import android.os.ParcelUuid;

/** The Bluetooth adapter of this device: there is one, it is on, and it bonds with nothing yet. */
public final class Blue {
    static final int STATE_ON = 12, STATE_OFF = 10;

    public static abstract class Manager extends IBluetoothManager.Stub {
        private final Adapter adapter = (Adapter) Sys.implement(Adapter.class);
        @Override public IBluetooth registerAdapter(IBluetoothManagerCallback cb) { return adapter; }
        @Override public int getState() { return STATE_ON; }
        @Override public boolean isEnabled() { return true; }
        @Override public boolean enable(String pkg) { return true; }
        @Override public boolean enableNoAutoConnect(String pkg) { return true; }
        @Override public boolean disable(String pkg, boolean persist) { return true; }
        @Override public String getAddress() { return "02:00:00:00:00:00"; }
        @Override public String getName() { return "Tinydroid"; }
        @Override public boolean isBleScanAlwaysAvailable() { return false; }
        @Override public boolean isBleAppPresent() { return false; }
    }

    public static abstract class Adapter extends IBluetooth.Stub {
        @Override public int getState() { return STATE_ON; }
        @Override public boolean enable(boolean quiet) { return true; }
        @Override public boolean disable() { return true; }
        @Override public String getAddress() { return "02:00:00:00:00:00"; }
        @Override public String getName() { return "Tinydroid"; }
        @Override public int getScanMode() { return 0; }
        @Override public boolean setScanMode(int mode, int duration) { return true; }
        @Override public boolean startDiscovery(String pkg, String featureId) { return true; }
        @Override public boolean cancelDiscovery() { return true; }
        @Override public boolean isDiscovering() { return false; }
        @Override public BluetoothDevice[] getBondedDevices() { return new BluetoothDevice[0]; }
        @Override public ParcelUuid[] getUuids() { return new ParcelUuid[0]; }
        @Override public int getDiscoverableTimeout() { return 120; }
        @Override public boolean setDiscoverableTimeout(int t) { return true; }
        @Override public boolean createBond(BluetoothDevice d, int transport, OobData oob) { return false; }
        @Override public boolean removeBond(BluetoothDevice d) { return false; }
    }
}
