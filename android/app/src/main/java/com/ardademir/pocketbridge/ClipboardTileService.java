package com.ardademir.pocketbridge;

import android.app.PendingIntent;
import android.content.Intent;
import android.os.Build;
import android.service.quicksettings.Tile;
import android.service.quicksettings.TileService;

/**
 * Quick Settings tile that sends the clipboard to the Mac with one tap. Only an app on the screen may
 * read the clipboard, so the tile opens {@link ClipboardTrampolineActivity} for a moment.
 */
public class ClipboardTileService extends TileService {
    private static final int REQUEST_CODE = 2001;

    @Override
    public void onStartListening() {
        super.onStartListening();
        Tile tile = getQsTile();
        if (tile == null) return;
        boolean isConnected = BluetoothBridgeService.isClientConnected();
        tile.setState(isConnected ? Tile.STATE_ACTIVE : Tile.STATE_INACTIVE);
        tile.setLabel(getString(R.string.tile_label));
        tile.setSubtitle(getString(isConnected ? R.string.svc_tile_connected : R.string.svc_tile_disconnected));
        tile.updateTile();
    }

    @SuppressWarnings("deprecation")
    @Override
    public void onClick() {
        super.onClick();
        Intent sendClipboard = new Intent(this, ClipboardTrampolineActivity.class)
            .addFlags(Intent.FLAG_ACTIVITY_NEW_TASK);
        if (Build.VERSION.SDK_INT >= Build.VERSION_CODES.UPSIDE_DOWN_CAKE) {
            startActivityAndCollapse(PendingIntent.getActivity(this, REQUEST_CODE, sendClipboard,
                PendingIntent.FLAG_IMMUTABLE | PendingIntent.FLAG_UPDATE_CURRENT));
        } else {
            startActivityAndCollapse(sendClipboard);
        }
    }
}
