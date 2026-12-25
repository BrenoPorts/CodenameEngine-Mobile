package funkin.options.categories;

class MobileOptions extends TreeMenuScreen {
	public function new() {
		super('optionsTree.mobile-name', 'optionsTree.mobile-desc', 'MobileOptions.');

		add(new Checkbox(getNameID('pcInput'), getDescID('pcInput'), 'pcInput'));
		add(new ArrayOption(getNameID('hapticsMode'), getDescID('hapticsMode'), funkin.mobile.system.Haptics.MODES, funkin.mobile.system.Haptics.MODES, 'hapticsMode', (_) -> funkin.mobile.system.Haptics.preview()));
		add(new NumOption(getNameID('hapticsIntensity'), getDescID('hapticsIntensity'), funkin.mobile.system.Haptics.MIN_INTENSITY, funkin.mobile.system.Haptics.MAX_INTENSITY, 0.1, 'hapticsIntensity', (_) -> funkin.mobile.system.Haptics.preview()));
	}
}
