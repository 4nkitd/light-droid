package tinydroid;

import android.net.wifi.p2p.IWifiP2pManager;
import android.os.Handler;
import android.os.IBinder;
import android.os.Looper;
import android.os.Messenger;

/** Wi-Fi Direct: the service answers, and there are no groups or peers. */
public abstract class P2p extends IWifiP2pManager.Stub {
    private final Messenger messenger = new Messenger(new Handler(Looper.getMainLooper()));
    @Override public Messenger getMessenger(IBinder binder) { return messenger; }
    @Override public Messenger getP2pStateMachineMessenger() { return messenger; }
}
