#!/bin/bash

if [ ! -e "lib" ]
then
	echo "You must run this script from the root of the project."
	exit 1
fi

python3 ./work/scripts/flutter_check.py ./work/data/project.json

if [ $? -ne 0 ]
then
	echo "Flutter check failed"
	exit 1
fi

echo "Switching to prod environment"
cd lib/config
rm env.dart
ln -s env.dart.prod env.dart
cd -

if [ "x$1" == "x" ]
then
	flutter build apk
	cp build/app/outputs/flutter-apk/app-release.apk /ramdisk/ekwallet.apk
else
	flutter build apk --debug
	cp build/app/outputs/flutter-apk/app-debug.apk /ramdisk/ekwallet.apk
fi

echo "Switching to dev environment"
cd lib/config
rm env.dart
ln -s env.dart.dev env.dart
cd -
