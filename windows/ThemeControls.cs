using System;
using System.Drawing;
using System.Windows.Forms;

namespace Flow {
    // Keep the native keyboard/navigation/accessibility model. Only paint
    // the parts WinForms exposes; do not change Windows' global theme.
    public static class ThemeControls {
        static readonly TextFormatFlags TextFlags = TextFormatFlags.VerticalCenter |
            TextFormatFlags.EndEllipsis | TextFormatFlags.NoPrefix | TextFormatFlags.SingleLine;

        public static void StyleCombo(ComboBox combo, Color panel, Color fg, Color selected, Color disabled) {
            if (combo.DrawMode != DrawMode.Normal || combo.DropDownStyle != ComboBoxStyle.DropDownList) return;
            combo.DrawMode = DrawMode.OwnerDrawFixed;
            combo.DrawItem += delegate(object sender, DrawItemEventArgs e) {
                bool edit = (e.State & DrawItemState.ComboBoxEdit) != 0;
                bool highlight = !edit && (e.State & DrawItemState.Selected) != 0;
                using (var b = new SolidBrush(highlight ? selected : panel)) e.Graphics.FillRectangle(b, e.Bounds);
                if (e.Index >= 0 && e.Index < combo.Items.Count) {
                    var rect = Rectangle.Inflate(e.Bounds, -4, 0);
                    TextRenderer.DrawText(e.Graphics, combo.GetItemText(combo.Items[e.Index]), e.Font ?? combo.Font,
                        rect, combo.Enabled ? fg : disabled, TextFlags | TextFormatFlags.Left);
                }
                if ((e.State & DrawItemState.Focus) != 0) ControlPaint.DrawFocusRectangle(e.Graphics, e.Bounds, fg, panel);
            };
        }

        public static void StyleTabs(TabControl tabs, Color bg, Color raised, Color fg, Color muted) {
            if (tabs.DrawMode != TabDrawMode.Normal) return;
            tabs.DrawMode = TabDrawMode.OwnerDrawFixed;
            tabs.DrawItem += delegate(object sender, DrawItemEventArgs e) {
                if (e.Index < 0 || e.Index >= tabs.TabPages.Count) return;
                bool active = e.Index == tabs.SelectedIndex;
                using (var b = new SolidBrush(active ? raised : bg)) e.Graphics.FillRectangle(b, e.Bounds);
                TextRenderer.DrawText(e.Graphics, tabs.TabPages[e.Index].Text, tabs.Font, e.Bounds,
                    active ? fg : muted, TextFlags | TextFormatFlags.HorizontalCenter);
            };
            foreach (TabPage page in tabs.TabPages) page.UseVisualStyleBackColor = false;
        }

        public static void StyleDisabledButton(Button button, Color raised, Color disabled) {
            button.Paint += delegate(object sender, PaintEventArgs e) {
                if (button.Enabled) return;
                using (var b = new SolidBrush(raised)) e.Graphics.FillRectangle(b, button.ClientRectangle);
                TextRenderer.DrawText(e.Graphics, button.Text, button.Font, button.ClientRectangle,
                    disabled, TextFlags | TextFormatFlags.HorizontalCenter);
            };
        }
    }
}
