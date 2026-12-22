/// The EPUB package reader and content converter (add-companion-texts
/// tasks 2.3 and 2.4).
library;

export 'css_subset.dart'
    show
        CssAlign,
        CssBook,
        CssElement,
        CssSource,
        CssStyle,
        CssStyleIndex,
        CssVerticalAlign,
        cssMediaAccepted;
export 'epub_content_converter.dart';
export 'epub_image_extractor.dart';
export 'epub_package.dart';
export 'epub_package_reader.dart'
    show EpubHref, readEpubPackage, resolveEpubHref;
export 'xhtml_converter.dart'
    show
        XhtmlConversion,
        XhtmlDocumentContext,
        convertXhtml,
        epubAnchorId,
        isConvertibleEpubImageType;
export 'xml_reader.dart'
    show
        XmlElement,
        XmlException,
        XmlLimits,
        XmlNode,
        XmlProblem,
        XmlText,
        decodeXmlBytes,
        parseXml,
        parseXmlRecovering;
