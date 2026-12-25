# Omarchy owns the charge limit

The laptop is almost always plugged in, so it should rest at 80%, which Omarchy's own charge limit already does. We built a hold at 95% in the battery plugin and removed it before it was ever turned on, because at 80% it would only repeat Omarchy's. The plugin records and charts, and changes charging only when the user presses its button, through `omarchy-battery-limit`.
