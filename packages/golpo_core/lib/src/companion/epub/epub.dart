/// The EPUB package reader (add-companion-texts task 2.3).
library;

export 'epub_package.dart';
export 'epub_package_reader.dart'
    show EpubHref, readEpubPackage, resolveEpubHref;
export 'xml_reader.dart'
    show XmlException, XmlProblem, decodeXmlBytes, parseXml;
