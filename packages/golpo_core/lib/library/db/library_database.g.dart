// GENERATED CODE - DO NOT MODIFY BY HAND

part of 'library_database.dart';

// ignore_for_file: type=lint
class $ItemsTable extends Items with TableInfo<$ItemsTable, Item> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ItemsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<ItemKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<ItemKind>($ItemsTable.$converterkind);
  static const VerificationMeta _parentIdMeta = const VerificationMeta(
    'parentId',
  );
  @override
  late final GeneratedColumn<String> parentId = GeneratedColumn<String>(
    'parent_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _sortOrderMeta = const VerificationMeta(
    'sortOrder',
  );
  @override
  late final GeneratedColumn<int> sortOrder = GeneratedColumn<int>(
    'sort_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleNormalizedMeta = const VerificationMeta(
    'titleNormalized',
  );
  @override
  late final GeneratedColumn<String> titleNormalized = GeneratedColumn<String>(
    'title_normalized',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _authorMeta = const VerificationMeta('author');
  @override
  late final GeneratedColumn<String> author = GeneratedColumn<String>(
    'author',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _coverPathMeta = const VerificationMeta(
    'coverPath',
  );
  @override
  late final GeneratedColumn<String> coverPath = GeneratedColumn<String>(
    'cover_path',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceUrlMeta = const VerificationMeta(
    'sourceUrl',
  );
  @override
  late final GeneratedColumn<String> sourceUrl = GeneratedColumn<String>(
    'source_url',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _contentHashMeta = const VerificationMeta(
    'contentHash',
  );
  @override
  late final GeneratedColumn<String> contentHash = GeneratedColumn<String>(
    'content_hash',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _addedAtMeta = const VerificationMeta(
    'addedAt',
  );
  @override
  late final GeneratedColumn<DateTime> addedAt = GeneratedColumn<DateTime>(
    'added_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorNormalizedMeta = const VerificationMeta(
    'authorNormalized',
  );
  @override
  late final GeneratedColumn<String> authorNormalized = GeneratedColumn<String>(
    'author_normalized',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    parentId,
    sortOrder,
    title,
    titleNormalized,
    author,
    coverPath,
    sourceId,
    sourceUrl,
    contentHash,
    addedAt,
    authorNormalized,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'items';
  @override
  VerificationContext validateIntegrity(
    Insertable<Item> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('parent_id')) {
      context.handle(
        _parentIdMeta,
        parentId.isAcceptableOrUnknown(data['parent_id']!, _parentIdMeta),
      );
    }
    if (data.containsKey('sort_order')) {
      context.handle(
        _sortOrderMeta,
        sortOrder.isAcceptableOrUnknown(data['sort_order']!, _sortOrderMeta),
      );
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('title_normalized')) {
      context.handle(
        _titleNormalizedMeta,
        titleNormalized.isAcceptableOrUnknown(
          data['title_normalized']!,
          _titleNormalizedMeta,
        ),
      );
    }
    if (data.containsKey('author')) {
      context.handle(
        _authorMeta,
        author.isAcceptableOrUnknown(data['author']!, _authorMeta),
      );
    }
    if (data.containsKey('cover_path')) {
      context.handle(
        _coverPathMeta,
        coverPath.isAcceptableOrUnknown(data['cover_path']!, _coverPathMeta),
      );
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    }
    if (data.containsKey('source_url')) {
      context.handle(
        _sourceUrlMeta,
        sourceUrl.isAcceptableOrUnknown(data['source_url']!, _sourceUrlMeta),
      );
    }
    if (data.containsKey('content_hash')) {
      context.handle(
        _contentHashMeta,
        contentHash.isAcceptableOrUnknown(
          data['content_hash']!,
          _contentHashMeta,
        ),
      );
    }
    if (data.containsKey('added_at')) {
      context.handle(
        _addedAtMeta,
        addedAt.isAcceptableOrUnknown(data['added_at']!, _addedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_addedAtMeta);
    }
    if (data.containsKey('author_normalized')) {
      context.handle(
        _authorNormalizedMeta,
        authorNormalized.isAcceptableOrUnknown(
          data['author_normalized']!,
          _authorNormalizedMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  Item map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Item(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: $ItemsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      parentId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}parent_id'],
      ),
      sortOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}sort_order'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      titleNormalized: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title_normalized'],
      )!,
      author: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author'],
      ),
      coverPath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}cover_path'],
      ),
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      ),
      sourceUrl: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_url'],
      ),
      contentHash: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}content_hash'],
      ),
      addedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}added_at'],
      )!,
      authorNormalized: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author_normalized'],
      )!,
    );
  }

  @override
  $ItemsTable createAlias(String alias) {
    return $ItemsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<ItemKind, String, String> $converterkind =
      const EnumNameConverter<ItemKind>(ItemKind.values);
}

class Item extends DataClass implements Insertable<Item> {
  /// UUID.
  final String id;

  /// Book or folder.
  final ItemKind kind;

  /// Containing folder; null at the library root. Deleting a folder removes
  /// everything inside it.
  final String? parentId;

  /// Position among siblings (manual order).
  final int sortOrder;

  /// Display title.
  final String title;

  /// Lower-cased, diacritic-free title used for search and sorting.
  final String titleNormalized;

  /// Author, books only.
  final String? author;

  /// Cover image path relative to the storage root.
  final String? coverPath;

  /// Plugin or import source label.
  final String? sourceId;

  /// Where the book was downloaded from, if it was.
  final String? sourceUrl;

  /// Content hash used for duplicate detection and backup restore.
  final String? contentHash;

  /// When the item entered the library.
  final DateTime addedAt;

  /// Lower-cased, diacritic-free author used for search (schema v3); empty
  /// for folders and books without an author.
  final String authorNormalized;
  const Item({
    required this.id,
    required this.kind,
    this.parentId,
    required this.sortOrder,
    required this.title,
    required this.titleNormalized,
    this.author,
    this.coverPath,
    this.sourceId,
    this.sourceUrl,
    this.contentHash,
    required this.addedAt,
    required this.authorNormalized,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['kind'] = Variable<String>($ItemsTable.$converterkind.toSql(kind));
    }
    if (!nullToAbsent || parentId != null) {
      map['parent_id'] = Variable<String>(parentId);
    }
    map['sort_order'] = Variable<int>(sortOrder);
    map['title'] = Variable<String>(title);
    map['title_normalized'] = Variable<String>(titleNormalized);
    if (!nullToAbsent || author != null) {
      map['author'] = Variable<String>(author);
    }
    if (!nullToAbsent || coverPath != null) {
      map['cover_path'] = Variable<String>(coverPath);
    }
    if (!nullToAbsent || sourceId != null) {
      map['source_id'] = Variable<String>(sourceId);
    }
    if (!nullToAbsent || sourceUrl != null) {
      map['source_url'] = Variable<String>(sourceUrl);
    }
    if (!nullToAbsent || contentHash != null) {
      map['content_hash'] = Variable<String>(contentHash);
    }
    map['added_at'] = Variable<DateTime>(addedAt);
    map['author_normalized'] = Variable<String>(authorNormalized);
    return map;
  }

  ItemsCompanion toCompanion(bool nullToAbsent) {
    return ItemsCompanion(
      id: Value(id),
      kind: Value(kind),
      parentId: parentId == null && nullToAbsent
          ? const Value.absent()
          : Value(parentId),
      sortOrder: Value(sortOrder),
      title: Value(title),
      titleNormalized: Value(titleNormalized),
      author: author == null && nullToAbsent
          ? const Value.absent()
          : Value(author),
      coverPath: coverPath == null && nullToAbsent
          ? const Value.absent()
          : Value(coverPath),
      sourceId: sourceId == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceId),
      sourceUrl: sourceUrl == null && nullToAbsent
          ? const Value.absent()
          : Value(sourceUrl),
      contentHash: contentHash == null && nullToAbsent
          ? const Value.absent()
          : Value(contentHash),
      addedAt: Value(addedAt),
      authorNormalized: Value(authorNormalized),
    );
  }

  factory Item.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Item(
      id: serializer.fromJson<String>(json['id']),
      kind: $ItemsTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      parentId: serializer.fromJson<String?>(json['parentId']),
      sortOrder: serializer.fromJson<int>(json['sortOrder']),
      title: serializer.fromJson<String>(json['title']),
      titleNormalized: serializer.fromJson<String>(json['titleNormalized']),
      author: serializer.fromJson<String?>(json['author']),
      coverPath: serializer.fromJson<String?>(json['coverPath']),
      sourceId: serializer.fromJson<String?>(json['sourceId']),
      sourceUrl: serializer.fromJson<String?>(json['sourceUrl']),
      contentHash: serializer.fromJson<String?>(json['contentHash']),
      addedAt: serializer.fromJson<DateTime>(json['addedAt']),
      authorNormalized: serializer.fromJson<String>(json['authorNormalized']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(
        $ItemsTable.$converterkind.toJson(kind),
      ),
      'parentId': serializer.toJson<String?>(parentId),
      'sortOrder': serializer.toJson<int>(sortOrder),
      'title': serializer.toJson<String>(title),
      'titleNormalized': serializer.toJson<String>(titleNormalized),
      'author': serializer.toJson<String?>(author),
      'coverPath': serializer.toJson<String?>(coverPath),
      'sourceId': serializer.toJson<String?>(sourceId),
      'sourceUrl': serializer.toJson<String?>(sourceUrl),
      'contentHash': serializer.toJson<String?>(contentHash),
      'addedAt': serializer.toJson<DateTime>(addedAt),
      'authorNormalized': serializer.toJson<String>(authorNormalized),
    };
  }

  Item copyWith({
    String? id,
    ItemKind? kind,
    Value<String?> parentId = const Value.absent(),
    int? sortOrder,
    String? title,
    String? titleNormalized,
    Value<String?> author = const Value.absent(),
    Value<String?> coverPath = const Value.absent(),
    Value<String?> sourceId = const Value.absent(),
    Value<String?> sourceUrl = const Value.absent(),
    Value<String?> contentHash = const Value.absent(),
    DateTime? addedAt,
    String? authorNormalized,
  }) => Item(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    parentId: parentId.present ? parentId.value : this.parentId,
    sortOrder: sortOrder ?? this.sortOrder,
    title: title ?? this.title,
    titleNormalized: titleNormalized ?? this.titleNormalized,
    author: author.present ? author.value : this.author,
    coverPath: coverPath.present ? coverPath.value : this.coverPath,
    sourceId: sourceId.present ? sourceId.value : this.sourceId,
    sourceUrl: sourceUrl.present ? sourceUrl.value : this.sourceUrl,
    contentHash: contentHash.present ? contentHash.value : this.contentHash,
    addedAt: addedAt ?? this.addedAt,
    authorNormalized: authorNormalized ?? this.authorNormalized,
  );
  Item copyWithCompanion(ItemsCompanion data) {
    return Item(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      parentId: data.parentId.present ? data.parentId.value : this.parentId,
      sortOrder: data.sortOrder.present ? data.sortOrder.value : this.sortOrder,
      title: data.title.present ? data.title.value : this.title,
      titleNormalized: data.titleNormalized.present
          ? data.titleNormalized.value
          : this.titleNormalized,
      author: data.author.present ? data.author.value : this.author,
      coverPath: data.coverPath.present ? data.coverPath.value : this.coverPath,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      sourceUrl: data.sourceUrl.present ? data.sourceUrl.value : this.sourceUrl,
      contentHash: data.contentHash.present
          ? data.contentHash.value
          : this.contentHash,
      addedAt: data.addedAt.present ? data.addedAt.value : this.addedAt,
      authorNormalized: data.authorNormalized.present
          ? data.authorNormalized.value
          : this.authorNormalized,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Item(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('title: $title, ')
          ..write('titleNormalized: $titleNormalized, ')
          ..write('author: $author, ')
          ..write('coverPath: $coverPath, ')
          ..write('sourceId: $sourceId, ')
          ..write('sourceUrl: $sourceUrl, ')
          ..write('contentHash: $contentHash, ')
          ..write('addedAt: $addedAt, ')
          ..write('authorNormalized: $authorNormalized')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    parentId,
    sortOrder,
    title,
    titleNormalized,
    author,
    coverPath,
    sourceId,
    sourceUrl,
    contentHash,
    addedAt,
    authorNormalized,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Item &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.parentId == this.parentId &&
          other.sortOrder == this.sortOrder &&
          other.title == this.title &&
          other.titleNormalized == this.titleNormalized &&
          other.author == this.author &&
          other.coverPath == this.coverPath &&
          other.sourceId == this.sourceId &&
          other.sourceUrl == this.sourceUrl &&
          other.contentHash == this.contentHash &&
          other.addedAt == this.addedAt &&
          other.authorNormalized == this.authorNormalized);
}

class ItemsCompanion extends UpdateCompanion<Item> {
  final Value<String> id;
  final Value<ItemKind> kind;
  final Value<String?> parentId;
  final Value<int> sortOrder;
  final Value<String> title;
  final Value<String> titleNormalized;
  final Value<String?> author;
  final Value<String?> coverPath;
  final Value<String?> sourceId;
  final Value<String?> sourceUrl;
  final Value<String?> contentHash;
  final Value<DateTime> addedAt;
  final Value<String> authorNormalized;
  final Value<int> rowid;
  const ItemsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    this.title = const Value.absent(),
    this.titleNormalized = const Value.absent(),
    this.author = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.sourceUrl = const Value.absent(),
    this.contentHash = const Value.absent(),
    this.addedAt = const Value.absent(),
    this.authorNormalized = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ItemsCompanion.insert({
    required String id,
    required ItemKind kind,
    this.parentId = const Value.absent(),
    this.sortOrder = const Value.absent(),
    required String title,
    this.titleNormalized = const Value.absent(),
    this.author = const Value.absent(),
    this.coverPath = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.sourceUrl = const Value.absent(),
    this.contentHash = const Value.absent(),
    required DateTime addedAt,
    this.authorNormalized = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       title = Value(title),
       addedAt = Value(addedAt);
  static Insertable<Item> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? parentId,
    Expression<int>? sortOrder,
    Expression<String>? title,
    Expression<String>? titleNormalized,
    Expression<String>? author,
    Expression<String>? coverPath,
    Expression<String>? sourceId,
    Expression<String>? sourceUrl,
    Expression<String>? contentHash,
    Expression<DateTime>? addedAt,
    Expression<String>? authorNormalized,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (parentId != null) 'parent_id': parentId,
      if (sortOrder != null) 'sort_order': sortOrder,
      if (title != null) 'title': title,
      if (titleNormalized != null) 'title_normalized': titleNormalized,
      if (author != null) 'author': author,
      if (coverPath != null) 'cover_path': coverPath,
      if (sourceId != null) 'source_id': sourceId,
      if (sourceUrl != null) 'source_url': sourceUrl,
      if (contentHash != null) 'content_hash': contentHash,
      if (addedAt != null) 'added_at': addedAt,
      if (authorNormalized != null) 'author_normalized': authorNormalized,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ItemsCompanion copyWith({
    Value<String>? id,
    Value<ItemKind>? kind,
    Value<String?>? parentId,
    Value<int>? sortOrder,
    Value<String>? title,
    Value<String>? titleNormalized,
    Value<String?>? author,
    Value<String?>? coverPath,
    Value<String?>? sourceId,
    Value<String?>? sourceUrl,
    Value<String?>? contentHash,
    Value<DateTime>? addedAt,
    Value<String>? authorNormalized,
    Value<int>? rowid,
  }) {
    return ItemsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      parentId: parentId ?? this.parentId,
      sortOrder: sortOrder ?? this.sortOrder,
      title: title ?? this.title,
      titleNormalized: titleNormalized ?? this.titleNormalized,
      author: author ?? this.author,
      coverPath: coverPath ?? this.coverPath,
      sourceId: sourceId ?? this.sourceId,
      sourceUrl: sourceUrl ?? this.sourceUrl,
      contentHash: contentHash ?? this.contentHash,
      addedAt: addedAt ?? this.addedAt,
      authorNormalized: authorNormalized ?? this.authorNormalized,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $ItemsTable.$converterkind.toSql(kind.value),
      );
    }
    if (parentId.present) {
      map['parent_id'] = Variable<String>(parentId.value);
    }
    if (sortOrder.present) {
      map['sort_order'] = Variable<int>(sortOrder.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (titleNormalized.present) {
      map['title_normalized'] = Variable<String>(titleNormalized.value);
    }
    if (author.present) {
      map['author'] = Variable<String>(author.value);
    }
    if (coverPath.present) {
      map['cover_path'] = Variable<String>(coverPath.value);
    }
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (sourceUrl.present) {
      map['source_url'] = Variable<String>(sourceUrl.value);
    }
    if (contentHash.present) {
      map['content_hash'] = Variable<String>(contentHash.value);
    }
    if (addedAt.present) {
      map['added_at'] = Variable<DateTime>(addedAt.value);
    }
    if (authorNormalized.present) {
      map['author_normalized'] = Variable<String>(authorNormalized.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ItemsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('parentId: $parentId, ')
          ..write('sortOrder: $sortOrder, ')
          ..write('title: $title, ')
          ..write('titleNormalized: $titleNormalized, ')
          ..write('author: $author, ')
          ..write('coverPath: $coverPath, ')
          ..write('sourceId: $sourceId, ')
          ..write('sourceUrl: $sourceUrl, ')
          ..write('contentHash: $contentHash, ')
          ..write('addedAt: $addedAt, ')
          ..write('authorNormalized: $authorNormalized, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BookPartsTable extends BookParts
    with TableInfo<$BookPartsTable, BookPart> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BookPartsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _partIndexMeta = const VerificationMeta(
    'partIndex',
  );
  @override
  late final GeneratedColumn<int> partIndex = GeneratedColumn<int>(
    'part_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _relativePathMeta = const VerificationMeta(
    'relativePath',
  );
  @override
  late final GeneratedColumn<String> relativePath = GeneratedColumn<String>(
    'relative_path',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _durationMsMeta = const VerificationMeta(
    'durationMs',
  );
  @override
  late final GeneratedColumn<int> durationMs = GeneratedColumn<int>(
    'duration_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _documentUriMeta = const VerificationMeta(
    'documentUri',
  );
  @override
  late final GeneratedColumn<String> documentUri = GeneratedColumn<String>(
    'document_uri',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _grantUriMeta = const VerificationMeta(
    'grantUri',
  );
  @override
  late final GeneratedColumn<String> grantUri = GeneratedColumn<String>(
    'grant_uri',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _displayNameMeta = const VerificationMeta(
    'displayName',
  );
  @override
  late final GeneratedColumn<String> displayName = GeneratedColumn<String>(
    'display_name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _modifiedAtMsMeta = const VerificationMeta(
    'modifiedAtMs',
  );
  @override
  late final GeneratedColumn<int> modifiedAtMs = GeneratedColumn<int>(
    'modified_at_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bookId,
    partIndex,
    relativePath,
    durationMs,
    sizeBytes,
    documentUri,
    grantUri,
    displayName,
    modifiedAtMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'book_parts';
  @override
  VerificationContext validateIntegrity(
    Insertable<BookPart> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('part_index')) {
      context.handle(
        _partIndexMeta,
        partIndex.isAcceptableOrUnknown(data['part_index']!, _partIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_partIndexMeta);
    }
    if (data.containsKey('relative_path')) {
      context.handle(
        _relativePathMeta,
        relativePath.isAcceptableOrUnknown(
          data['relative_path']!,
          _relativePathMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_relativePathMeta);
    }
    if (data.containsKey('duration_ms')) {
      context.handle(
        _durationMsMeta,
        durationMs.isAcceptableOrUnknown(data['duration_ms']!, _durationMsMeta),
      );
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    }
    if (data.containsKey('document_uri')) {
      context.handle(
        _documentUriMeta,
        documentUri.isAcceptableOrUnknown(
          data['document_uri']!,
          _documentUriMeta,
        ),
      );
    }
    if (data.containsKey('grant_uri')) {
      context.handle(
        _grantUriMeta,
        grantUri.isAcceptableOrUnknown(data['grant_uri']!, _grantUriMeta),
      );
    }
    if (data.containsKey('display_name')) {
      context.handle(
        _displayNameMeta,
        displayName.isAcceptableOrUnknown(
          data['display_name']!,
          _displayNameMeta,
        ),
      );
    }
    if (data.containsKey('modified_at_ms')) {
      context.handle(
        _modifiedAtMsMeta,
        modifiedAtMs.isAcceptableOrUnknown(
          data['modified_at_ms']!,
          _modifiedAtMsMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {bookId, partIndex},
  ];
  @override
  BookPart map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BookPart(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      partIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}part_index'],
      )!,
      relativePath: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}relative_path'],
      )!,
      durationMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}duration_ms'],
      )!,
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      documentUri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}document_uri'],
      ),
      grantUri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}grant_uri'],
      ),
      displayName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}display_name'],
      ),
      modifiedAtMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}modified_at_ms'],
      ),
    );
  }

  @override
  $BookPartsTable createAlias(String alias) {
    return $BookPartsTable(attachedDatabase, alias);
  }
}

class BookPart extends DataClass implements Insertable<BookPart> {
  /// UUID.
  final String id;

  /// Owning book.
  final String bookId;

  /// Zero-based order within the book.
  final int partIndex;

  /// File path relative to the book's directory.
  final String relativePath;

  /// Duration in milliseconds.
  final int durationMs;

  /// Size in bytes.
  final int sizeBytes;

  /// Document reference of a linked file (Android document URI); null for a
  /// part copied into Golpo's storage. Non-null means the part is linked and
  /// [relativePath] is its display path inside the link.
  final String? documentUri;

  /// The persisted grant that covers [documentUri]: the document itself for
  /// a picked file, the tree for a folder.
  final String? grantUri;

  /// File name shown for a linked part.
  final String? displayName;

  /// Last-modified time of the linked document, epoch milliseconds.
  final int? modifiedAtMs;
  const BookPart({
    required this.id,
    required this.bookId,
    required this.partIndex,
    required this.relativePath,
    required this.durationMs,
    required this.sizeBytes,
    this.documentUri,
    this.grantUri,
    this.displayName,
    this.modifiedAtMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['book_id'] = Variable<String>(bookId);
    map['part_index'] = Variable<int>(partIndex);
    map['relative_path'] = Variable<String>(relativePath);
    map['duration_ms'] = Variable<int>(durationMs);
    map['size_bytes'] = Variable<int>(sizeBytes);
    if (!nullToAbsent || documentUri != null) {
      map['document_uri'] = Variable<String>(documentUri);
    }
    if (!nullToAbsent || grantUri != null) {
      map['grant_uri'] = Variable<String>(grantUri);
    }
    if (!nullToAbsent || displayName != null) {
      map['display_name'] = Variable<String>(displayName);
    }
    if (!nullToAbsent || modifiedAtMs != null) {
      map['modified_at_ms'] = Variable<int>(modifiedAtMs);
    }
    return map;
  }

  BookPartsCompanion toCompanion(bool nullToAbsent) {
    return BookPartsCompanion(
      id: Value(id),
      bookId: Value(bookId),
      partIndex: Value(partIndex),
      relativePath: Value(relativePath),
      durationMs: Value(durationMs),
      sizeBytes: Value(sizeBytes),
      documentUri: documentUri == null && nullToAbsent
          ? const Value.absent()
          : Value(documentUri),
      grantUri: grantUri == null && nullToAbsent
          ? const Value.absent()
          : Value(grantUri),
      displayName: displayName == null && nullToAbsent
          ? const Value.absent()
          : Value(displayName),
      modifiedAtMs: modifiedAtMs == null && nullToAbsent
          ? const Value.absent()
          : Value(modifiedAtMs),
    );
  }

  factory BookPart.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BookPart(
      id: serializer.fromJson<String>(json['id']),
      bookId: serializer.fromJson<String>(json['bookId']),
      partIndex: serializer.fromJson<int>(json['partIndex']),
      relativePath: serializer.fromJson<String>(json['relativePath']),
      durationMs: serializer.fromJson<int>(json['durationMs']),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      documentUri: serializer.fromJson<String?>(json['documentUri']),
      grantUri: serializer.fromJson<String?>(json['grantUri']),
      displayName: serializer.fromJson<String?>(json['displayName']),
      modifiedAtMs: serializer.fromJson<int?>(json['modifiedAtMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'bookId': serializer.toJson<String>(bookId),
      'partIndex': serializer.toJson<int>(partIndex),
      'relativePath': serializer.toJson<String>(relativePath),
      'durationMs': serializer.toJson<int>(durationMs),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'documentUri': serializer.toJson<String?>(documentUri),
      'grantUri': serializer.toJson<String?>(grantUri),
      'displayName': serializer.toJson<String?>(displayName),
      'modifiedAtMs': serializer.toJson<int?>(modifiedAtMs),
    };
  }

  BookPart copyWith({
    String? id,
    String? bookId,
    int? partIndex,
    String? relativePath,
    int? durationMs,
    int? sizeBytes,
    Value<String?> documentUri = const Value.absent(),
    Value<String?> grantUri = const Value.absent(),
    Value<String?> displayName = const Value.absent(),
    Value<int?> modifiedAtMs = const Value.absent(),
  }) => BookPart(
    id: id ?? this.id,
    bookId: bookId ?? this.bookId,
    partIndex: partIndex ?? this.partIndex,
    relativePath: relativePath ?? this.relativePath,
    durationMs: durationMs ?? this.durationMs,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    documentUri: documentUri.present ? documentUri.value : this.documentUri,
    grantUri: grantUri.present ? grantUri.value : this.grantUri,
    displayName: displayName.present ? displayName.value : this.displayName,
    modifiedAtMs: modifiedAtMs.present ? modifiedAtMs.value : this.modifiedAtMs,
  );
  BookPart copyWithCompanion(BookPartsCompanion data) {
    return BookPart(
      id: data.id.present ? data.id.value : this.id,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      partIndex: data.partIndex.present ? data.partIndex.value : this.partIndex,
      relativePath: data.relativePath.present
          ? data.relativePath.value
          : this.relativePath,
      durationMs: data.durationMs.present
          ? data.durationMs.value
          : this.durationMs,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      documentUri: data.documentUri.present
          ? data.documentUri.value
          : this.documentUri,
      grantUri: data.grantUri.present ? data.grantUri.value : this.grantUri,
      displayName: data.displayName.present
          ? data.displayName.value
          : this.displayName,
      modifiedAtMs: data.modifiedAtMs.present
          ? data.modifiedAtMs.value
          : this.modifiedAtMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BookPart(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('partIndex: $partIndex, ')
          ..write('relativePath: $relativePath, ')
          ..write('durationMs: $durationMs, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('documentUri: $documentUri, ')
          ..write('grantUri: $grantUri, ')
          ..write('displayName: $displayName, ')
          ..write('modifiedAtMs: $modifiedAtMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bookId,
    partIndex,
    relativePath,
    durationMs,
    sizeBytes,
    documentUri,
    grantUri,
    displayName,
    modifiedAtMs,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BookPart &&
          other.id == this.id &&
          other.bookId == this.bookId &&
          other.partIndex == this.partIndex &&
          other.relativePath == this.relativePath &&
          other.durationMs == this.durationMs &&
          other.sizeBytes == this.sizeBytes &&
          other.documentUri == this.documentUri &&
          other.grantUri == this.grantUri &&
          other.displayName == this.displayName &&
          other.modifiedAtMs == this.modifiedAtMs);
}

class BookPartsCompanion extends UpdateCompanion<BookPart> {
  final Value<String> id;
  final Value<String> bookId;
  final Value<int> partIndex;
  final Value<String> relativePath;
  final Value<int> durationMs;
  final Value<int> sizeBytes;
  final Value<String?> documentUri;
  final Value<String?> grantUri;
  final Value<String?> displayName;
  final Value<int?> modifiedAtMs;
  final Value<int> rowid;
  const BookPartsCompanion({
    this.id = const Value.absent(),
    this.bookId = const Value.absent(),
    this.partIndex = const Value.absent(),
    this.relativePath = const Value.absent(),
    this.durationMs = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.documentUri = const Value.absent(),
    this.grantUri = const Value.absent(),
    this.displayName = const Value.absent(),
    this.modifiedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BookPartsCompanion.insert({
    required String id,
    required String bookId,
    required int partIndex,
    required String relativePath,
    this.durationMs = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.documentUri = const Value.absent(),
    this.grantUri = const Value.absent(),
    this.displayName = const Value.absent(),
    this.modifiedAtMs = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       bookId = Value(bookId),
       partIndex = Value(partIndex),
       relativePath = Value(relativePath);
  static Insertable<BookPart> custom({
    Expression<String>? id,
    Expression<String>? bookId,
    Expression<int>? partIndex,
    Expression<String>? relativePath,
    Expression<int>? durationMs,
    Expression<int>? sizeBytes,
    Expression<String>? documentUri,
    Expression<String>? grantUri,
    Expression<String>? displayName,
    Expression<int>? modifiedAtMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bookId != null) 'book_id': bookId,
      if (partIndex != null) 'part_index': partIndex,
      if (relativePath != null) 'relative_path': relativePath,
      if (durationMs != null) 'duration_ms': durationMs,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (documentUri != null) 'document_uri': documentUri,
      if (grantUri != null) 'grant_uri': grantUri,
      if (displayName != null) 'display_name': displayName,
      if (modifiedAtMs != null) 'modified_at_ms': modifiedAtMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BookPartsCompanion copyWith({
    Value<String>? id,
    Value<String>? bookId,
    Value<int>? partIndex,
    Value<String>? relativePath,
    Value<int>? durationMs,
    Value<int>? sizeBytes,
    Value<String?>? documentUri,
    Value<String?>? grantUri,
    Value<String?>? displayName,
    Value<int?>? modifiedAtMs,
    Value<int>? rowid,
  }) {
    return BookPartsCompanion(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      partIndex: partIndex ?? this.partIndex,
      relativePath: relativePath ?? this.relativePath,
      durationMs: durationMs ?? this.durationMs,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      documentUri: documentUri ?? this.documentUri,
      grantUri: grantUri ?? this.grantUri,
      displayName: displayName ?? this.displayName,
      modifiedAtMs: modifiedAtMs ?? this.modifiedAtMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (partIndex.present) {
      map['part_index'] = Variable<int>(partIndex.value);
    }
    if (relativePath.present) {
      map['relative_path'] = Variable<String>(relativePath.value);
    }
    if (durationMs.present) {
      map['duration_ms'] = Variable<int>(durationMs.value);
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (documentUri.present) {
      map['document_uri'] = Variable<String>(documentUri.value);
    }
    if (grantUri.present) {
      map['grant_uri'] = Variable<String>(grantUri.value);
    }
    if (displayName.present) {
      map['display_name'] = Variable<String>(displayName.value);
    }
    if (modifiedAtMs.present) {
      map['modified_at_ms'] = Variable<int>(modifiedAtMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BookPartsCompanion(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('partIndex: $partIndex, ')
          ..write('relativePath: $relativePath, ')
          ..write('durationMs: $durationMs, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('documentUri: $documentUri, ')
          ..write('grantUri: $grantUri, ')
          ..write('displayName: $displayName, ')
          ..write('modifiedAtMs: $modifiedAtMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $LinkedGrantsTable extends LinkedGrants
    with TableInfo<$LinkedGrantsTable, LinkedGrant> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $LinkedGrantsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _uriMeta = const VerificationMeta('uri');
  @override
  late final GeneratedColumn<String> uri = GeneratedColumn<String>(
    'uri',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"kind\" IN ('document', 'tree')"),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _takenAtMeta = const VerificationMeta(
    'takenAt',
  );
  @override
  late final GeneratedColumn<int> takenAt = GeneratedColumn<int>(
    'taken_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [uri, kind, takenAt];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'linked_grants';
  @override
  VerificationContext validateIntegrity(
    Insertable<LinkedGrant> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('uri')) {
      context.handle(
        _uriMeta,
        uri.isAcceptableOrUnknown(data['uri']!, _uriMeta),
      );
    } else if (isInserting) {
      context.missing(_uriMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('taken_at')) {
      context.handle(
        _takenAtMeta,
        takenAt.isAcceptableOrUnknown(data['taken_at']!, _takenAtMeta),
      );
    } else if (isInserting) {
      context.missing(_takenAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {uri};
  @override
  LinkedGrant map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return LinkedGrant(
      uri: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}uri'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      takenAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}taken_at'],
      )!,
    );
  }

  @override
  $LinkedGrantsTable createAlias(String alias) {
    return $LinkedGrantsTable(attachedDatabase, alias);
  }
}

class LinkedGrant extends DataClass implements Insertable<LinkedGrant> {
  /// The grant's URI.
  final String uri;

  /// `document` for a single picked file, `tree` for a picked folder.
  final String kind;

  /// When the grant was taken, epoch milliseconds.
  final int takenAt;
  const LinkedGrant({
    required this.uri,
    required this.kind,
    required this.takenAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['uri'] = Variable<String>(uri);
    map['kind'] = Variable<String>(kind);
    map['taken_at'] = Variable<int>(takenAt);
    return map;
  }

  LinkedGrantsCompanion toCompanion(bool nullToAbsent) {
    return LinkedGrantsCompanion(
      uri: Value(uri),
      kind: Value(kind),
      takenAt: Value(takenAt),
    );
  }

  factory LinkedGrant.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return LinkedGrant(
      uri: serializer.fromJson<String>(json['uri']),
      kind: serializer.fromJson<String>(json['kind']),
      takenAt: serializer.fromJson<int>(json['takenAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'uri': serializer.toJson<String>(uri),
      'kind': serializer.toJson<String>(kind),
      'takenAt': serializer.toJson<int>(takenAt),
    };
  }

  LinkedGrant copyWith({String? uri, String? kind, int? takenAt}) =>
      LinkedGrant(
        uri: uri ?? this.uri,
        kind: kind ?? this.kind,
        takenAt: takenAt ?? this.takenAt,
      );
  LinkedGrant copyWithCompanion(LinkedGrantsCompanion data) {
    return LinkedGrant(
      uri: data.uri.present ? data.uri.value : this.uri,
      kind: data.kind.present ? data.kind.value : this.kind,
      takenAt: data.takenAt.present ? data.takenAt.value : this.takenAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('LinkedGrant(')
          ..write('uri: $uri, ')
          ..write('kind: $kind, ')
          ..write('takenAt: $takenAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(uri, kind, takenAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is LinkedGrant &&
          other.uri == this.uri &&
          other.kind == this.kind &&
          other.takenAt == this.takenAt);
}

class LinkedGrantsCompanion extends UpdateCompanion<LinkedGrant> {
  final Value<String> uri;
  final Value<String> kind;
  final Value<int> takenAt;
  final Value<int> rowid;
  const LinkedGrantsCompanion({
    this.uri = const Value.absent(),
    this.kind = const Value.absent(),
    this.takenAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  LinkedGrantsCompanion.insert({
    required String uri,
    required String kind,
    required int takenAt,
    this.rowid = const Value.absent(),
  }) : uri = Value(uri),
       kind = Value(kind),
       takenAt = Value(takenAt);
  static Insertable<LinkedGrant> custom({
    Expression<String>? uri,
    Expression<String>? kind,
    Expression<int>? takenAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (uri != null) 'uri': uri,
      if (kind != null) 'kind': kind,
      if (takenAt != null) 'taken_at': takenAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  LinkedGrantsCompanion copyWith({
    Value<String>? uri,
    Value<String>? kind,
    Value<int>? takenAt,
    Value<int>? rowid,
  }) {
    return LinkedGrantsCompanion(
      uri: uri ?? this.uri,
      kind: kind ?? this.kind,
      takenAt: takenAt ?? this.takenAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (uri.present) {
      map['uri'] = Variable<String>(uri.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (takenAt.present) {
      map['taken_at'] = Variable<int>(takenAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('LinkedGrantsCompanion(')
          ..write('uri: $uri, ')
          ..write('kind: $kind, ')
          ..write('takenAt: $takenAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ChaptersTable extends Chapters with TableInfo<$ChaptersTable, Chapter> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChaptersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _chapterIndexMeta = const VerificationMeta(
    'chapterIndex',
  );
  @override
  late final GeneratedColumn<int> chapterIndex = GeneratedColumn<int>(
    'chapter_index',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bookId,
    chapterIndex,
    title,
    startMs,
    endMs,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chapters';
  @override
  VerificationContext validateIntegrity(
    Insertable<Chapter> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('chapter_index')) {
      context.handle(
        _chapterIndexMeta,
        chapterIndex.isAcceptableOrUnknown(
          data['chapter_index']!,
          _chapterIndexMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_chapterIndexMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  List<Set<GeneratedColumn>> get uniqueKeys => [
    {bookId, chapterIndex},
  ];
  @override
  Chapter map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Chapter(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      chapterIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}chapter_index'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
    );
  }

  @override
  $ChaptersTable createAlias(String alias) {
    return $ChaptersTable(attachedDatabase, alias);
  }
}

class Chapter extends DataClass implements Insertable<Chapter> {
  /// UUID.
  final String id;

  /// Owning book.
  final String bookId;

  /// Zero-based order within the book.
  final int chapterIndex;

  /// Chapter title.
  final String title;

  /// Start offset in milliseconds from the start of the book.
  final int startMs;

  /// End offset in milliseconds from the start of the book.
  final int endMs;
  const Chapter({
    required this.id,
    required this.bookId,
    required this.chapterIndex,
    required this.title,
    required this.startMs,
    required this.endMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['book_id'] = Variable<String>(bookId);
    map['chapter_index'] = Variable<int>(chapterIndex);
    map['title'] = Variable<String>(title);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    return map;
  }

  ChaptersCompanion toCompanion(bool nullToAbsent) {
    return ChaptersCompanion(
      id: Value(id),
      bookId: Value(bookId),
      chapterIndex: Value(chapterIndex),
      title: Value(title),
      startMs: Value(startMs),
      endMs: Value(endMs),
    );
  }

  factory Chapter.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Chapter(
      id: serializer.fromJson<String>(json['id']),
      bookId: serializer.fromJson<String>(json['bookId']),
      chapterIndex: serializer.fromJson<int>(json['chapterIndex']),
      title: serializer.fromJson<String>(json['title']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'bookId': serializer.toJson<String>(bookId),
      'chapterIndex': serializer.toJson<int>(chapterIndex),
      'title': serializer.toJson<String>(title),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
    };
  }

  Chapter copyWith({
    String? id,
    String? bookId,
    int? chapterIndex,
    String? title,
    int? startMs,
    int? endMs,
  }) => Chapter(
    id: id ?? this.id,
    bookId: bookId ?? this.bookId,
    chapterIndex: chapterIndex ?? this.chapterIndex,
    title: title ?? this.title,
    startMs: startMs ?? this.startMs,
    endMs: endMs ?? this.endMs,
  );
  Chapter copyWithCompanion(ChaptersCompanion data) {
    return Chapter(
      id: data.id.present ? data.id.value : this.id,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      chapterIndex: data.chapterIndex.present
          ? data.chapterIndex.value
          : this.chapterIndex,
      title: data.title.present ? data.title.value : this.title,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Chapter(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('chapterIndex: $chapterIndex, ')
          ..write('title: $title, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(id, bookId, chapterIndex, title, startMs, endMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Chapter &&
          other.id == this.id &&
          other.bookId == this.bookId &&
          other.chapterIndex == this.chapterIndex &&
          other.title == this.title &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs);
}

class ChaptersCompanion extends UpdateCompanion<Chapter> {
  final Value<String> id;
  final Value<String> bookId;
  final Value<int> chapterIndex;
  final Value<String> title;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<int> rowid;
  const ChaptersCompanion({
    this.id = const Value.absent(),
    this.bookId = const Value.absent(),
    this.chapterIndex = const Value.absent(),
    this.title = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChaptersCompanion.insert({
    required String id,
    required String bookId,
    required int chapterIndex,
    required String title,
    required int startMs,
    required int endMs,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       bookId = Value(bookId),
       chapterIndex = Value(chapterIndex),
       title = Value(title),
       startMs = Value(startMs),
       endMs = Value(endMs);
  static Insertable<Chapter> custom({
    Expression<String>? id,
    Expression<String>? bookId,
    Expression<int>? chapterIndex,
    Expression<String>? title,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bookId != null) 'book_id': bookId,
      if (chapterIndex != null) 'chapter_index': chapterIndex,
      if (title != null) 'title': title,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChaptersCompanion copyWith({
    Value<String>? id,
    Value<String>? bookId,
    Value<int>? chapterIndex,
    Value<String>? title,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<int>? rowid,
  }) {
    return ChaptersCompanion(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      chapterIndex: chapterIndex ?? this.chapterIndex,
      title: title ?? this.title,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (chapterIndex.present) {
      map['chapter_index'] = Variable<int>(chapterIndex.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChaptersCompanion(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('chapterIndex: $chapterIndex, ')
          ..write('title: $title, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ProgressTable extends Progress
    with TableInfo<$ProgressTable, ProgressData> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ProgressTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _positionMsMeta = const VerificationMeta(
    'positionMs',
  );
  @override
  late final GeneratedColumn<int> positionMs = GeneratedColumn<int>(
    'position_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _finishedMeta = const VerificationMeta(
    'finished',
  );
  @override
  late final GeneratedColumn<bool> finished = GeneratedColumn<bool>(
    'finished',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("finished" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _positionBeforeFinishMsMeta =
      const VerificationMeta('positionBeforeFinishMs');
  @override
  late final GeneratedColumn<int> positionBeforeFinishMs = GeneratedColumn<int>(
    'position_before_finish_ms',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPauseAtMeta = const VerificationMeta(
    'lastPauseAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPauseAt = GeneratedColumn<DateTime>(
    'last_pause_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _speedMeta = const VerificationMeta('speed');
  @override
  late final GeneratedColumn<double> speed = GeneratedColumn<double>(
    'speed',
    aliasedName,
    true,
    type: DriftSqlType.double,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastPlayedAtMeta = const VerificationMeta(
    'lastPlayedAt',
  );
  @override
  late final GeneratedColumn<DateTime> lastPlayedAt = GeneratedColumn<DateTime>(
    'last_played_at',
    aliasedName,
    true,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    positionMs,
    finished,
    positionBeforeFinishMs,
    lastPauseAt,
    speed,
    lastPlayedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'progress';
  @override
  VerificationContext validateIntegrity(
    Insertable<ProgressData> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('position_ms')) {
      context.handle(
        _positionMsMeta,
        positionMs.isAcceptableOrUnknown(data['position_ms']!, _positionMsMeta),
      );
    }
    if (data.containsKey('finished')) {
      context.handle(
        _finishedMeta,
        finished.isAcceptableOrUnknown(data['finished']!, _finishedMeta),
      );
    }
    if (data.containsKey('position_before_finish_ms')) {
      context.handle(
        _positionBeforeFinishMsMeta,
        positionBeforeFinishMs.isAcceptableOrUnknown(
          data['position_before_finish_ms']!,
          _positionBeforeFinishMsMeta,
        ),
      );
    }
    if (data.containsKey('last_pause_at')) {
      context.handle(
        _lastPauseAtMeta,
        lastPauseAt.isAcceptableOrUnknown(
          data['last_pause_at']!,
          _lastPauseAtMeta,
        ),
      );
    }
    if (data.containsKey('speed')) {
      context.handle(
        _speedMeta,
        speed.isAcceptableOrUnknown(data['speed']!, _speedMeta),
      );
    }
    if (data.containsKey('last_played_at')) {
      context.handle(
        _lastPlayedAtMeta,
        lastPlayedAt.isAcceptableOrUnknown(
          data['last_played_at']!,
          _lastPlayedAtMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  ProgressData map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ProgressData(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      positionMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_ms'],
      )!,
      finished: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}finished'],
      )!,
      positionBeforeFinishMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position_before_finish_ms'],
      ),
      lastPauseAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_pause_at'],
      ),
      speed: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}speed'],
      ),
      lastPlayedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}last_played_at'],
      ),
    );
  }

  @override
  $ProgressTable createAlias(String alias) {
    return $ProgressTable(attachedDatabase, alias);
  }
}

class ProgressData extends DataClass implements Insertable<ProgressData> {
  /// The book this row belongs to.
  final String bookId;

  /// Position in milliseconds from the start of the book.
  final int positionMs;

  /// Whether the book is marked finished.
  final bool finished;

  /// Position kept when a book was marked finished, so it can be undone.
  final int? positionBeforeFinishMs;

  /// When playback last paused (used by smart rewind).
  final DateTime? lastPauseAt;

  /// Per-book playback speed; null means use the global speed.
  final double? speed;

  /// When the book was last played; null if never.
  final DateTime? lastPlayedAt;
  const ProgressData({
    required this.bookId,
    required this.positionMs,
    required this.finished,
    this.positionBeforeFinishMs,
    this.lastPauseAt,
    this.speed,
    this.lastPlayedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['position_ms'] = Variable<int>(positionMs);
    map['finished'] = Variable<bool>(finished);
    if (!nullToAbsent || positionBeforeFinishMs != null) {
      map['position_before_finish_ms'] = Variable<int>(positionBeforeFinishMs);
    }
    if (!nullToAbsent || lastPauseAt != null) {
      map['last_pause_at'] = Variable<DateTime>(lastPauseAt);
    }
    if (!nullToAbsent || speed != null) {
      map['speed'] = Variable<double>(speed);
    }
    if (!nullToAbsent || lastPlayedAt != null) {
      map['last_played_at'] = Variable<DateTime>(lastPlayedAt);
    }
    return map;
  }

  ProgressCompanion toCompanion(bool nullToAbsent) {
    return ProgressCompanion(
      bookId: Value(bookId),
      positionMs: Value(positionMs),
      finished: Value(finished),
      positionBeforeFinishMs: positionBeforeFinishMs == null && nullToAbsent
          ? const Value.absent()
          : Value(positionBeforeFinishMs),
      lastPauseAt: lastPauseAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPauseAt),
      speed: speed == null && nullToAbsent
          ? const Value.absent()
          : Value(speed),
      lastPlayedAt: lastPlayedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(lastPlayedAt),
    );
  }

  factory ProgressData.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ProgressData(
      bookId: serializer.fromJson<String>(json['bookId']),
      positionMs: serializer.fromJson<int>(json['positionMs']),
      finished: serializer.fromJson<bool>(json['finished']),
      positionBeforeFinishMs: serializer.fromJson<int?>(
        json['positionBeforeFinishMs'],
      ),
      lastPauseAt: serializer.fromJson<DateTime?>(json['lastPauseAt']),
      speed: serializer.fromJson<double?>(json['speed']),
      lastPlayedAt: serializer.fromJson<DateTime?>(json['lastPlayedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'positionMs': serializer.toJson<int>(positionMs),
      'finished': serializer.toJson<bool>(finished),
      'positionBeforeFinishMs': serializer.toJson<int?>(positionBeforeFinishMs),
      'lastPauseAt': serializer.toJson<DateTime?>(lastPauseAt),
      'speed': serializer.toJson<double?>(speed),
      'lastPlayedAt': serializer.toJson<DateTime?>(lastPlayedAt),
    };
  }

  ProgressData copyWith({
    String? bookId,
    int? positionMs,
    bool? finished,
    Value<int?> positionBeforeFinishMs = const Value.absent(),
    Value<DateTime?> lastPauseAt = const Value.absent(),
    Value<double?> speed = const Value.absent(),
    Value<DateTime?> lastPlayedAt = const Value.absent(),
  }) => ProgressData(
    bookId: bookId ?? this.bookId,
    positionMs: positionMs ?? this.positionMs,
    finished: finished ?? this.finished,
    positionBeforeFinishMs: positionBeforeFinishMs.present
        ? positionBeforeFinishMs.value
        : this.positionBeforeFinishMs,
    lastPauseAt: lastPauseAt.present ? lastPauseAt.value : this.lastPauseAt,
    speed: speed.present ? speed.value : this.speed,
    lastPlayedAt: lastPlayedAt.present ? lastPlayedAt.value : this.lastPlayedAt,
  );
  ProgressData copyWithCompanion(ProgressCompanion data) {
    return ProgressData(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      positionMs: data.positionMs.present
          ? data.positionMs.value
          : this.positionMs,
      finished: data.finished.present ? data.finished.value : this.finished,
      positionBeforeFinishMs: data.positionBeforeFinishMs.present
          ? data.positionBeforeFinishMs.value
          : this.positionBeforeFinishMs,
      lastPauseAt: data.lastPauseAt.present
          ? data.lastPauseAt.value
          : this.lastPauseAt,
      speed: data.speed.present ? data.speed.value : this.speed,
      lastPlayedAt: data.lastPlayedAt.present
          ? data.lastPlayedAt.value
          : this.lastPlayedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ProgressData(')
          ..write('bookId: $bookId, ')
          ..write('positionMs: $positionMs, ')
          ..write('finished: $finished, ')
          ..write('positionBeforeFinishMs: $positionBeforeFinishMs, ')
          ..write('lastPauseAt: $lastPauseAt, ')
          ..write('speed: $speed, ')
          ..write('lastPlayedAt: $lastPlayedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    positionMs,
    finished,
    positionBeforeFinishMs,
    lastPauseAt,
    speed,
    lastPlayedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ProgressData &&
          other.bookId == this.bookId &&
          other.positionMs == this.positionMs &&
          other.finished == this.finished &&
          other.positionBeforeFinishMs == this.positionBeforeFinishMs &&
          other.lastPauseAt == this.lastPauseAt &&
          other.speed == this.speed &&
          other.lastPlayedAt == this.lastPlayedAt);
}

class ProgressCompanion extends UpdateCompanion<ProgressData> {
  final Value<String> bookId;
  final Value<int> positionMs;
  final Value<bool> finished;
  final Value<int?> positionBeforeFinishMs;
  final Value<DateTime?> lastPauseAt;
  final Value<double?> speed;
  final Value<DateTime?> lastPlayedAt;
  final Value<int> rowid;
  const ProgressCompanion({
    this.bookId = const Value.absent(),
    this.positionMs = const Value.absent(),
    this.finished = const Value.absent(),
    this.positionBeforeFinishMs = const Value.absent(),
    this.lastPauseAt = const Value.absent(),
    this.speed = const Value.absent(),
    this.lastPlayedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ProgressCompanion.insert({
    required String bookId,
    this.positionMs = const Value.absent(),
    this.finished = const Value.absent(),
    this.positionBeforeFinishMs = const Value.absent(),
    this.lastPauseAt = const Value.absent(),
    this.speed = const Value.absent(),
    this.lastPlayedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId);
  static Insertable<ProgressData> custom({
    Expression<String>? bookId,
    Expression<int>? positionMs,
    Expression<bool>? finished,
    Expression<int>? positionBeforeFinishMs,
    Expression<DateTime>? lastPauseAt,
    Expression<double>? speed,
    Expression<DateTime>? lastPlayedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (positionMs != null) 'position_ms': positionMs,
      if (finished != null) 'finished': finished,
      if (positionBeforeFinishMs != null)
        'position_before_finish_ms': positionBeforeFinishMs,
      if (lastPauseAt != null) 'last_pause_at': lastPauseAt,
      if (speed != null) 'speed': speed,
      if (lastPlayedAt != null) 'last_played_at': lastPlayedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ProgressCompanion copyWith({
    Value<String>? bookId,
    Value<int>? positionMs,
    Value<bool>? finished,
    Value<int?>? positionBeforeFinishMs,
    Value<DateTime?>? lastPauseAt,
    Value<double?>? speed,
    Value<DateTime?>? lastPlayedAt,
    Value<int>? rowid,
  }) {
    return ProgressCompanion(
      bookId: bookId ?? this.bookId,
      positionMs: positionMs ?? this.positionMs,
      finished: finished ?? this.finished,
      positionBeforeFinishMs:
          positionBeforeFinishMs ?? this.positionBeforeFinishMs,
      lastPauseAt: lastPauseAt ?? this.lastPauseAt,
      speed: speed ?? this.speed,
      lastPlayedAt: lastPlayedAt ?? this.lastPlayedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (positionMs.present) {
      map['position_ms'] = Variable<int>(positionMs.value);
    }
    if (finished.present) {
      map['finished'] = Variable<bool>(finished.value);
    }
    if (positionBeforeFinishMs.present) {
      map['position_before_finish_ms'] = Variable<int>(
        positionBeforeFinishMs.value,
      );
    }
    if (lastPauseAt.present) {
      map['last_pause_at'] = Variable<DateTime>(lastPauseAt.value);
    }
    if (speed.present) {
      map['speed'] = Variable<double>(speed.value);
    }
    if (lastPlayedAt.present) {
      map['last_played_at'] = Variable<DateTime>(lastPlayedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ProgressCompanion(')
          ..write('bookId: $bookId, ')
          ..write('positionMs: $positionMs, ')
          ..write('finished: $finished, ')
          ..write('positionBeforeFinishMs: $positionBeforeFinishMs, ')
          ..write('lastPauseAt: $lastPauseAt, ')
          ..write('speed: $speed, ')
          ..write('lastPlayedAt: $lastPlayedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $SettingsTable extends Settings with TableInfo<$SettingsTable, Setting> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $SettingsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _keyMeta = const VerificationMeta('key');
  @override
  late final GeneratedColumn<String> key = GeneratedColumn<String>(
    'key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [key, value];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'settings';
  @override
  VerificationContext validateIntegrity(
    Insertable<Setting> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('key')) {
      context.handle(
        _keyMeta,
        key.isAcceptableOrUnknown(data['key']!, _keyMeta),
      );
    } else if (isInserting) {
      context.missing(_keyMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    } else if (isInserting) {
      context.missing(_valueMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {key};
  @override
  Setting map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return Setting(
      key: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}key'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      )!,
    );
  }

  @override
  $SettingsTable createAlias(String alias) {
    return $SettingsTable(attachedDatabase, alias);
  }
}

class Setting extends DataClass implements Insertable<Setting> {
  /// Setting key.
  final String key;

  /// Setting value, usually JSON.
  final String value;
  const Setting({required this.key, required this.value});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['key'] = Variable<String>(key);
    map['value'] = Variable<String>(value);
    return map;
  }

  SettingsCompanion toCompanion(bool nullToAbsent) {
    return SettingsCompanion(key: Value(key), value: Value(value));
  }

  factory Setting.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return Setting(
      key: serializer.fromJson<String>(json['key']),
      value: serializer.fromJson<String>(json['value']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'key': serializer.toJson<String>(key),
      'value': serializer.toJson<String>(value),
    };
  }

  Setting copyWith({String? key, String? value}) =>
      Setting(key: key ?? this.key, value: value ?? this.value);
  Setting copyWithCompanion(SettingsCompanion data) {
    return Setting(
      key: data.key.present ? data.key.value : this.key,
      value: data.value.present ? data.value.value : this.value,
    );
  }

  @override
  String toString() {
    return (StringBuffer('Setting(')
          ..write('key: $key, ')
          ..write('value: $value')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(key, value);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is Setting && other.key == this.key && other.value == this.value);
}

class SettingsCompanion extends UpdateCompanion<Setting> {
  final Value<String> key;
  final Value<String> value;
  final Value<int> rowid;
  const SettingsCompanion({
    this.key = const Value.absent(),
    this.value = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  SettingsCompanion.insert({
    required String key,
    required String value,
    this.rowid = const Value.absent(),
  }) : key = Value(key),
       value = Value(value);
  static Insertable<Setting> custom({
    Expression<String>? key,
    Expression<String>? value,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (key != null) 'key': key,
      if (value != null) 'value': value,
      if (rowid != null) 'rowid': rowid,
    });
  }

  SettingsCompanion copyWith({
    Value<String>? key,
    Value<String>? value,
    Value<int>? rowid,
  }) {
    return SettingsCompanion(
      key: key ?? this.key,
      value: value ?? this.value,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (key.present) {
      map['key'] = Variable<String>(key.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('SettingsCompanion(')
          ..write('key: $key, ')
          ..write('value: $value, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AcquisitionAttemptsTable extends AcquisitionAttempts
    with TableInfo<$AcquisitionAttemptsTable, AcquisitionAttemptRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AcquisitionAttemptsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginNameMeta = const VerificationMeta(
    'pluginName',
  );
  @override
  late final GeneratedColumn<String> pluginName = GeneratedColumn<String>(
    'plugin_name',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sourceIdMeta = const VerificationMeta(
    'sourceId',
  );
  @override
  late final GeneratedColumn<String> sourceId = GeneratedColumn<String>(
    'source_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _methodMeta = const VerificationMeta('method');
  @override
  late final GeneratedColumn<String> method = GeneratedColumn<String>(
    'method',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _creditCostMeta = const VerificationMeta(
    'creditCost',
  );
  @override
  late final GeneratedColumn<int> creditCost = GeneratedColumn<int>(
    'credit_cost',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confirmationKindMeta = const VerificationMeta(
    'confirmationKind',
  );
  @override
  late final GeneratedColumn<String> confirmationKind = GeneratedColumn<String>(
    'confirmation_kind',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"confirmation_kind\" = 'sheet'"),
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant('sheet'),
  );
  @override
  late final GeneratedColumnWithTypeConverter<AcquisitionOutcome, String>
  outcome =
      GeneratedColumn<String>(
        'outcome',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<AcquisitionOutcome>(
        $AcquisitionAttemptsTable.$converteroutcome,
      );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _errorMessageMeta = const VerificationMeta(
    'errorMessage',
  );
  @override
  late final GeneratedColumn<String> errorMessage = GeneratedColumn<String>(
    'error_message',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _startedAtMeta = const VerificationMeta(
    'startedAt',
  );
  @override
  late final GeneratedColumn<int> startedAt = GeneratedColumn<int>(
    'started_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _finishedAtMeta = const VerificationMeta(
    'finishedAt',
  );
  @override
  late final GeneratedColumn<int> finishedAt = GeneratedColumn<int>(
    'finished_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _libraryBookIdMeta = const VerificationMeta(
    'libraryBookId',
  );
  @override
  late final GeneratedColumn<String> libraryBookId = GeneratedColumn<String>(
    'library_book_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    pluginId,
    pluginName,
    sourceId,
    title,
    method,
    creditCost,
    confirmationKind,
    outcome,
    errorCode,
    errorMessage,
    startedAt,
    finishedAt,
    libraryBookId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'acquisition_attempts';
  @override
  VerificationContext validateIntegrity(
    Insertable<AcquisitionAttemptRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginIdMeta);
    }
    if (data.containsKey('plugin_name')) {
      context.handle(
        _pluginNameMeta,
        pluginName.isAcceptableOrUnknown(data['plugin_name']!, _pluginNameMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginNameMeta);
    }
    if (data.containsKey('source_id')) {
      context.handle(
        _sourceIdMeta,
        sourceId.isAcceptableOrUnknown(data['source_id']!, _sourceIdMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('method')) {
      context.handle(
        _methodMeta,
        method.isAcceptableOrUnknown(data['method']!, _methodMeta),
      );
    } else if (isInserting) {
      context.missing(_methodMeta);
    }
    if (data.containsKey('credit_cost')) {
      context.handle(
        _creditCostMeta,
        creditCost.isAcceptableOrUnknown(data['credit_cost']!, _creditCostMeta),
      );
    } else if (isInserting) {
      context.missing(_creditCostMeta);
    }
    if (data.containsKey('confirmation_kind')) {
      context.handle(
        _confirmationKindMeta,
        confirmationKind.isAcceptableOrUnknown(
          data['confirmation_kind']!,
          _confirmationKindMeta,
        ),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('error_message')) {
      context.handle(
        _errorMessageMeta,
        errorMessage.isAcceptableOrUnknown(
          data['error_message']!,
          _errorMessageMeta,
        ),
      );
    }
    if (data.containsKey('started_at')) {
      context.handle(
        _startedAtMeta,
        startedAt.isAcceptableOrUnknown(data['started_at']!, _startedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_startedAtMeta);
    }
    if (data.containsKey('finished_at')) {
      context.handle(
        _finishedAtMeta,
        finishedAt.isAcceptableOrUnknown(data['finished_at']!, _finishedAtMeta),
      );
    }
    if (data.containsKey('library_book_id')) {
      context.handle(
        _libraryBookIdMeta,
        libraryBookId.isAcceptableOrUnknown(
          data['library_book_id']!,
          _libraryBookIdMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  AcquisitionAttemptRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AcquisitionAttemptRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      )!,
      pluginName: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_name'],
      )!,
      sourceId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      method: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}method'],
      )!,
      creditCost: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}credit_cost'],
      )!,
      confirmationKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}confirmation_kind'],
      )!,
      outcome: $AcquisitionAttemptsTable.$converteroutcome.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}outcome'],
        )!,
      ),
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      errorMessage: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_message'],
      ),
      startedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}started_at'],
      )!,
      finishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}finished_at'],
      ),
      libraryBookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}library_book_id'],
      ),
    );
  }

  @override
  $AcquisitionAttemptsTable createAlias(String alias) {
    return $AcquisitionAttemptsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<AcquisitionOutcome, String, String>
  $converteroutcome = const EnumNameConverter<AcquisitionOutcome>(
    AcquisitionOutcome.values,
  );
}

class AcquisitionAttemptRow extends DataClass
    implements Insertable<AcquisitionAttemptRow> {
  /// Attempt id (generated by the audit store).
  final String id;

  /// The plugin's id. Plain text: not a reference.
  final String pluginId;

  /// The plugin's display name when the attempt started, so the history
  /// reads well after the plugin is removed.
  final String pluginName;

  /// The book's id at the source.
  final String sourceId;

  /// The book's title when the attempt started.
  final String title;

  /// Acquisition method (`credit`).
  final String method;

  /// Cost shown in the confirmation, in credits.
  final int creditCost;

  /// How the user confirmed; always `sheet`.
  final String confirmationKind;

  /// How the attempt ended.
  final AcquisitionOutcome outcome;

  /// Error code of a failed or uncertain attempt.
  final String? errorCode;

  /// Short sanitised message of a failed or uncertain attempt.
  final String? errorMessage;

  /// When the attempt started, epoch milliseconds (UTC).
  final int startedAt;

  /// When the outcome was recorded, epoch milliseconds; null while pending.
  final int? finishedAt;

  /// The library book a completed attempt created. Plain text: the record
  /// outlives the book.
  final String? libraryBookId;
  const AcquisitionAttemptRow({
    required this.id,
    required this.pluginId,
    required this.pluginName,
    required this.sourceId,
    required this.title,
    required this.method,
    required this.creditCost,
    required this.confirmationKind,
    required this.outcome,
    this.errorCode,
    this.errorMessage,
    required this.startedAt,
    this.finishedAt,
    this.libraryBookId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    map['plugin_id'] = Variable<String>(pluginId);
    map['plugin_name'] = Variable<String>(pluginName);
    map['source_id'] = Variable<String>(sourceId);
    map['title'] = Variable<String>(title);
    map['method'] = Variable<String>(method);
    map['credit_cost'] = Variable<int>(creditCost);
    map['confirmation_kind'] = Variable<String>(confirmationKind);
    {
      map['outcome'] = Variable<String>(
        $AcquisitionAttemptsTable.$converteroutcome.toSql(outcome),
      );
    }
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    if (!nullToAbsent || errorMessage != null) {
      map['error_message'] = Variable<String>(errorMessage);
    }
    map['started_at'] = Variable<int>(startedAt);
    if (!nullToAbsent || finishedAt != null) {
      map['finished_at'] = Variable<int>(finishedAt);
    }
    if (!nullToAbsent || libraryBookId != null) {
      map['library_book_id'] = Variable<String>(libraryBookId);
    }
    return map;
  }

  AcquisitionAttemptsCompanion toCompanion(bool nullToAbsent) {
    return AcquisitionAttemptsCompanion(
      id: Value(id),
      pluginId: Value(pluginId),
      pluginName: Value(pluginName),
      sourceId: Value(sourceId),
      title: Value(title),
      method: Value(method),
      creditCost: Value(creditCost),
      confirmationKind: Value(confirmationKind),
      outcome: Value(outcome),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      errorMessage: errorMessage == null && nullToAbsent
          ? const Value.absent()
          : Value(errorMessage),
      startedAt: Value(startedAt),
      finishedAt: finishedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(finishedAt),
      libraryBookId: libraryBookId == null && nullToAbsent
          ? const Value.absent()
          : Value(libraryBookId),
    );
  }

  factory AcquisitionAttemptRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AcquisitionAttemptRow(
      id: serializer.fromJson<String>(json['id']),
      pluginId: serializer.fromJson<String>(json['pluginId']),
      pluginName: serializer.fromJson<String>(json['pluginName']),
      sourceId: serializer.fromJson<String>(json['sourceId']),
      title: serializer.fromJson<String>(json['title']),
      method: serializer.fromJson<String>(json['method']),
      creditCost: serializer.fromJson<int>(json['creditCost']),
      confirmationKind: serializer.fromJson<String>(json['confirmationKind']),
      outcome: $AcquisitionAttemptsTable.$converteroutcome.fromJson(
        serializer.fromJson<String>(json['outcome']),
      ),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      errorMessage: serializer.fromJson<String?>(json['errorMessage']),
      startedAt: serializer.fromJson<int>(json['startedAt']),
      finishedAt: serializer.fromJson<int?>(json['finishedAt']),
      libraryBookId: serializer.fromJson<String?>(json['libraryBookId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'pluginId': serializer.toJson<String>(pluginId),
      'pluginName': serializer.toJson<String>(pluginName),
      'sourceId': serializer.toJson<String>(sourceId),
      'title': serializer.toJson<String>(title),
      'method': serializer.toJson<String>(method),
      'creditCost': serializer.toJson<int>(creditCost),
      'confirmationKind': serializer.toJson<String>(confirmationKind),
      'outcome': serializer.toJson<String>(
        $AcquisitionAttemptsTable.$converteroutcome.toJson(outcome),
      ),
      'errorCode': serializer.toJson<String?>(errorCode),
      'errorMessage': serializer.toJson<String?>(errorMessage),
      'startedAt': serializer.toJson<int>(startedAt),
      'finishedAt': serializer.toJson<int?>(finishedAt),
      'libraryBookId': serializer.toJson<String?>(libraryBookId),
    };
  }

  AcquisitionAttemptRow copyWith({
    String? id,
    String? pluginId,
    String? pluginName,
    String? sourceId,
    String? title,
    String? method,
    int? creditCost,
    String? confirmationKind,
    AcquisitionOutcome? outcome,
    Value<String?> errorCode = const Value.absent(),
    Value<String?> errorMessage = const Value.absent(),
    int? startedAt,
    Value<int?> finishedAt = const Value.absent(),
    Value<String?> libraryBookId = const Value.absent(),
  }) => AcquisitionAttemptRow(
    id: id ?? this.id,
    pluginId: pluginId ?? this.pluginId,
    pluginName: pluginName ?? this.pluginName,
    sourceId: sourceId ?? this.sourceId,
    title: title ?? this.title,
    method: method ?? this.method,
    creditCost: creditCost ?? this.creditCost,
    confirmationKind: confirmationKind ?? this.confirmationKind,
    outcome: outcome ?? this.outcome,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    errorMessage: errorMessage.present ? errorMessage.value : this.errorMessage,
    startedAt: startedAt ?? this.startedAt,
    finishedAt: finishedAt.present ? finishedAt.value : this.finishedAt,
    libraryBookId: libraryBookId.present
        ? libraryBookId.value
        : this.libraryBookId,
  );
  AcquisitionAttemptRow copyWithCompanion(AcquisitionAttemptsCompanion data) {
    return AcquisitionAttemptRow(
      id: data.id.present ? data.id.value : this.id,
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      pluginName: data.pluginName.present
          ? data.pluginName.value
          : this.pluginName,
      sourceId: data.sourceId.present ? data.sourceId.value : this.sourceId,
      title: data.title.present ? data.title.value : this.title,
      method: data.method.present ? data.method.value : this.method,
      creditCost: data.creditCost.present
          ? data.creditCost.value
          : this.creditCost,
      confirmationKind: data.confirmationKind.present
          ? data.confirmationKind.value
          : this.confirmationKind,
      outcome: data.outcome.present ? data.outcome.value : this.outcome,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      errorMessage: data.errorMessage.present
          ? data.errorMessage.value
          : this.errorMessage,
      startedAt: data.startedAt.present ? data.startedAt.value : this.startedAt,
      finishedAt: data.finishedAt.present
          ? data.finishedAt.value
          : this.finishedAt,
      libraryBookId: data.libraryBookId.present
          ? data.libraryBookId.value
          : this.libraryBookId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AcquisitionAttemptRow(')
          ..write('id: $id, ')
          ..write('pluginId: $pluginId, ')
          ..write('pluginName: $pluginName, ')
          ..write('sourceId: $sourceId, ')
          ..write('title: $title, ')
          ..write('method: $method, ')
          ..write('creditCost: $creditCost, ')
          ..write('confirmationKind: $confirmationKind, ')
          ..write('outcome: $outcome, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('startedAt: $startedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('libraryBookId: $libraryBookId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    pluginId,
    pluginName,
    sourceId,
    title,
    method,
    creditCost,
    confirmationKind,
    outcome,
    errorCode,
    errorMessage,
    startedAt,
    finishedAt,
    libraryBookId,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AcquisitionAttemptRow &&
          other.id == this.id &&
          other.pluginId == this.pluginId &&
          other.pluginName == this.pluginName &&
          other.sourceId == this.sourceId &&
          other.title == this.title &&
          other.method == this.method &&
          other.creditCost == this.creditCost &&
          other.confirmationKind == this.confirmationKind &&
          other.outcome == this.outcome &&
          other.errorCode == this.errorCode &&
          other.errorMessage == this.errorMessage &&
          other.startedAt == this.startedAt &&
          other.finishedAt == this.finishedAt &&
          other.libraryBookId == this.libraryBookId);
}

class AcquisitionAttemptsCompanion
    extends UpdateCompanion<AcquisitionAttemptRow> {
  final Value<String> id;
  final Value<String> pluginId;
  final Value<String> pluginName;
  final Value<String> sourceId;
  final Value<String> title;
  final Value<String> method;
  final Value<int> creditCost;
  final Value<String> confirmationKind;
  final Value<AcquisitionOutcome> outcome;
  final Value<String?> errorCode;
  final Value<String?> errorMessage;
  final Value<int> startedAt;
  final Value<int?> finishedAt;
  final Value<String?> libraryBookId;
  final Value<int> rowid;
  const AcquisitionAttemptsCompanion({
    this.id = const Value.absent(),
    this.pluginId = const Value.absent(),
    this.pluginName = const Value.absent(),
    this.sourceId = const Value.absent(),
    this.title = const Value.absent(),
    this.method = const Value.absent(),
    this.creditCost = const Value.absent(),
    this.confirmationKind = const Value.absent(),
    this.outcome = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    this.startedAt = const Value.absent(),
    this.finishedAt = const Value.absent(),
    this.libraryBookId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AcquisitionAttemptsCompanion.insert({
    required String id,
    required String pluginId,
    required String pluginName,
    required String sourceId,
    required String title,
    required String method,
    required int creditCost,
    this.confirmationKind = const Value.absent(),
    required AcquisitionOutcome outcome,
    this.errorCode = const Value.absent(),
    this.errorMessage = const Value.absent(),
    required int startedAt,
    this.finishedAt = const Value.absent(),
    this.libraryBookId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       pluginId = Value(pluginId),
       pluginName = Value(pluginName),
       sourceId = Value(sourceId),
       title = Value(title),
       method = Value(method),
       creditCost = Value(creditCost),
       outcome = Value(outcome),
       startedAt = Value(startedAt);
  static Insertable<AcquisitionAttemptRow> custom({
    Expression<String>? id,
    Expression<String>? pluginId,
    Expression<String>? pluginName,
    Expression<String>? sourceId,
    Expression<String>? title,
    Expression<String>? method,
    Expression<int>? creditCost,
    Expression<String>? confirmationKind,
    Expression<String>? outcome,
    Expression<String>? errorCode,
    Expression<String>? errorMessage,
    Expression<int>? startedAt,
    Expression<int>? finishedAt,
    Expression<String>? libraryBookId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (pluginId != null) 'plugin_id': pluginId,
      if (pluginName != null) 'plugin_name': pluginName,
      if (sourceId != null) 'source_id': sourceId,
      if (title != null) 'title': title,
      if (method != null) 'method': method,
      if (creditCost != null) 'credit_cost': creditCost,
      if (confirmationKind != null) 'confirmation_kind': confirmationKind,
      if (outcome != null) 'outcome': outcome,
      if (errorCode != null) 'error_code': errorCode,
      if (errorMessage != null) 'error_message': errorMessage,
      if (startedAt != null) 'started_at': startedAt,
      if (finishedAt != null) 'finished_at': finishedAt,
      if (libraryBookId != null) 'library_book_id': libraryBookId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AcquisitionAttemptsCompanion copyWith({
    Value<String>? id,
    Value<String>? pluginId,
    Value<String>? pluginName,
    Value<String>? sourceId,
    Value<String>? title,
    Value<String>? method,
    Value<int>? creditCost,
    Value<String>? confirmationKind,
    Value<AcquisitionOutcome>? outcome,
    Value<String?>? errorCode,
    Value<String?>? errorMessage,
    Value<int>? startedAt,
    Value<int?>? finishedAt,
    Value<String?>? libraryBookId,
    Value<int>? rowid,
  }) {
    return AcquisitionAttemptsCompanion(
      id: id ?? this.id,
      pluginId: pluginId ?? this.pluginId,
      pluginName: pluginName ?? this.pluginName,
      sourceId: sourceId ?? this.sourceId,
      title: title ?? this.title,
      method: method ?? this.method,
      creditCost: creditCost ?? this.creditCost,
      confirmationKind: confirmationKind ?? this.confirmationKind,
      outcome: outcome ?? this.outcome,
      errorCode: errorCode ?? this.errorCode,
      errorMessage: errorMessage ?? this.errorMessage,
      startedAt: startedAt ?? this.startedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      libraryBookId: libraryBookId ?? this.libraryBookId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (pluginName.present) {
      map['plugin_name'] = Variable<String>(pluginName.value);
    }
    if (sourceId.present) {
      map['source_id'] = Variable<String>(sourceId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (method.present) {
      map['method'] = Variable<String>(method.value);
    }
    if (creditCost.present) {
      map['credit_cost'] = Variable<int>(creditCost.value);
    }
    if (confirmationKind.present) {
      map['confirmation_kind'] = Variable<String>(confirmationKind.value);
    }
    if (outcome.present) {
      map['outcome'] = Variable<String>(
        $AcquisitionAttemptsTable.$converteroutcome.toSql(outcome.value),
      );
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (errorMessage.present) {
      map['error_message'] = Variable<String>(errorMessage.value);
    }
    if (startedAt.present) {
      map['started_at'] = Variable<int>(startedAt.value);
    }
    if (finishedAt.present) {
      map['finished_at'] = Variable<int>(finishedAt.value);
    }
    if (libraryBookId.present) {
      map['library_book_id'] = Variable<String>(libraryBookId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AcquisitionAttemptsCompanion(')
          ..write('id: $id, ')
          ..write('pluginId: $pluginId, ')
          ..write('pluginName: $pluginName, ')
          ..write('sourceId: $sourceId, ')
          ..write('title: $title, ')
          ..write('method: $method, ')
          ..write('creditCost: $creditCost, ')
          ..write('confirmationKind: $confirmationKind, ')
          ..write('outcome: $outcome, ')
          ..write('errorCode: $errorCode, ')
          ..write('errorMessage: $errorMessage, ')
          ..write('startedAt: $startedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('libraryBookId: $libraryBookId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $CompanionTextsTable extends CompanionTexts
    with TableInfo<$CompanionTextsTable, CompanionTextRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $CompanionTextsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'UNIQUE REFERENCES items (id) ON DELETE SET NULL',
    ),
  );
  static const VerificationMeta _formatMeta = const VerificationMeta('format');
  @override
  late final GeneratedColumn<String> format = GeneratedColumn<String>(
    'format',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"format\" IN ('epub', 'mobi', 'txt')"),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorsMeta = const VerificationMeta(
    'authors',
  );
  @override
  late final GeneratedColumn<String> authors = GeneratedColumn<String>(
    'authors',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultValue: const Constant(''),
  );
  static const VerificationMeta _languageMeta = const VerificationMeta(
    'language',
  );
  @override
  late final GeneratedColumn<String> language = GeneratedColumn<String>(
    'language',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sourceKindMeta = const VerificationMeta(
    'sourceKind',
  );
  @override
  late final GeneratedColumn<String> sourceKind = GeneratedColumn<String>(
    'source_kind',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"source_kind\" IN ('device', 'plugin')"),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _pluginItemIdMeta = const VerificationMeta(
    'pluginItemId',
  );
  @override
  late final GeneratedColumn<String> pluginItemId = GeneratedColumn<String>(
    'plugin_item_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _sizeMeta = const VerificationMeta('size');
  @override
  late final GeneratedColumn<int> size = GeneratedColumn<int>(
    'size',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"size" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
    'sha256',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _convertedVersionMeta = const VerificationMeta(
    'convertedVersion',
  );
  @override
  late final GeneratedColumn<int> convertedVersion = GeneratedColumn<int>(
    'converted_version',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wholeBookEstimateMeta = const VerificationMeta(
    'wholeBookEstimate',
  );
  @override
  late final GeneratedColumn<bool> wholeBookEstimate = GeneratedColumn<bool>(
    'whole_book_estimate',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("whole_book_estimate" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _importedAtMeta = const VerificationMeta(
    'importedAt',
  );
  @override
  late final GeneratedColumn<DateTime> importedAt = GeneratedColumn<DateTime>(
    'imported_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    bookId,
    format,
    title,
    authors,
    language,
    sourceKind,
    pluginId,
    pluginItemId,
    size,
    sha256,
    convertedVersion,
    wholeBookEstimate,
    importedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'companion_texts';
  @override
  VerificationContext validateIntegrity(
    Insertable<CompanionTextRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    }
    if (data.containsKey('format')) {
      context.handle(
        _formatMeta,
        format.isAcceptableOrUnknown(data['format']!, _formatMeta),
      );
    } else if (isInserting) {
      context.missing(_formatMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('authors')) {
      context.handle(
        _authorsMeta,
        authors.isAcceptableOrUnknown(data['authors']!, _authorsMeta),
      );
    }
    if (data.containsKey('language')) {
      context.handle(
        _languageMeta,
        language.isAcceptableOrUnknown(data['language']!, _languageMeta),
      );
    }
    if (data.containsKey('source_kind')) {
      context.handle(
        _sourceKindMeta,
        sourceKind.isAcceptableOrUnknown(data['source_kind']!, _sourceKindMeta),
      );
    } else if (isInserting) {
      context.missing(_sourceKindMeta);
    }
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    }
    if (data.containsKey('plugin_item_id')) {
      context.handle(
        _pluginItemIdMeta,
        pluginItemId.isAcceptableOrUnknown(
          data['plugin_item_id']!,
          _pluginItemIdMeta,
        ),
      );
    }
    if (data.containsKey('size')) {
      context.handle(
        _sizeMeta,
        size.isAcceptableOrUnknown(data['size']!, _sizeMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeMeta);
    }
    if (data.containsKey('sha256')) {
      context.handle(
        _sha256Meta,
        sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta),
      );
    } else if (isInserting) {
      context.missing(_sha256Meta);
    }
    if (data.containsKey('converted_version')) {
      context.handle(
        _convertedVersionMeta,
        convertedVersion.isAcceptableOrUnknown(
          data['converted_version']!,
          _convertedVersionMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_convertedVersionMeta);
    }
    if (data.containsKey('whole_book_estimate')) {
      context.handle(
        _wholeBookEstimateMeta,
        wholeBookEstimate.isAcceptableOrUnknown(
          data['whole_book_estimate']!,
          _wholeBookEstimateMeta,
        ),
      );
    }
    if (data.containsKey('imported_at')) {
      context.handle(
        _importedAtMeta,
        importedAt.isAcceptableOrUnknown(data['imported_at']!, _importedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_importedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  CompanionTextRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return CompanionTextRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      ),
      format: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}format'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      authors: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}authors'],
      )!,
      language: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}language'],
      ),
      sourceKind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}source_kind'],
      )!,
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      ),
      pluginItemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_item_id'],
      ),
      size: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size'],
      )!,
      sha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sha256'],
      )!,
      convertedVersion: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}converted_version'],
      )!,
      wholeBookEstimate: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}whole_book_estimate'],
      )!,
      importedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}imported_at'],
      )!,
    );
  }

  @override
  $CompanionTextsTable createAlias(String alias) {
    return $CompanionTextsTable(attachedDatabase, alias);
  }
}

class CompanionTextRow extends DataClass
    implements Insertable<CompanionTextRow> {
  /// UUID; names the text's directory under the storage root.
  final String id;

  /// The linked audiobook; null for an unlinked text.
  final String? bookId;

  /// `epub`, `mobi` or `txt`.
  final String format;

  /// Display title.
  final String title;

  /// Authors, display text.
  final String authors;

  /// BCP 47 language tag; null when unknown.
  final String? language;

  /// `device` (picked file) or `plugin` (downloaded through a plugin).
  final String sourceKind;

  /// The plugin that supplied the text; null for `device`.
  final String? pluginId;

  /// The text's id at the plugin; null for `device`.
  final String? pluginItemId;

  /// Size of the stored original in bytes.
  final int size;

  /// SHA-256 of the stored original, lower-case hex.
  final String sha256;

  /// Version of the converter that wrote the cache; a bump rebuilds it.
  final int convertedVersion;

  /// Per-book opt-in to a whole-book proportional estimate for a one-file
  /// audiobook without chapters (design D16).
  final bool wholeBookEstimate;

  /// When the text entered Golpo.
  final DateTime importedAt;
  const CompanionTextRow({
    required this.id,
    this.bookId,
    required this.format,
    required this.title,
    required this.authors,
    this.language,
    required this.sourceKind,
    this.pluginId,
    this.pluginItemId,
    required this.size,
    required this.sha256,
    required this.convertedVersion,
    required this.wholeBookEstimate,
    required this.importedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    if (!nullToAbsent || bookId != null) {
      map['book_id'] = Variable<String>(bookId);
    }
    map['format'] = Variable<String>(format);
    map['title'] = Variable<String>(title);
    map['authors'] = Variable<String>(authors);
    if (!nullToAbsent || language != null) {
      map['language'] = Variable<String>(language);
    }
    map['source_kind'] = Variable<String>(sourceKind);
    if (!nullToAbsent || pluginId != null) {
      map['plugin_id'] = Variable<String>(pluginId);
    }
    if (!nullToAbsent || pluginItemId != null) {
      map['plugin_item_id'] = Variable<String>(pluginItemId);
    }
    map['size'] = Variable<int>(size);
    map['sha256'] = Variable<String>(sha256);
    map['converted_version'] = Variable<int>(convertedVersion);
    map['whole_book_estimate'] = Variable<bool>(wholeBookEstimate);
    map['imported_at'] = Variable<DateTime>(importedAt);
    return map;
  }

  CompanionTextsCompanion toCompanion(bool nullToAbsent) {
    return CompanionTextsCompanion(
      id: Value(id),
      bookId: bookId == null && nullToAbsent
          ? const Value.absent()
          : Value(bookId),
      format: Value(format),
      title: Value(title),
      authors: Value(authors),
      language: language == null && nullToAbsent
          ? const Value.absent()
          : Value(language),
      sourceKind: Value(sourceKind),
      pluginId: pluginId == null && nullToAbsent
          ? const Value.absent()
          : Value(pluginId),
      pluginItemId: pluginItemId == null && nullToAbsent
          ? const Value.absent()
          : Value(pluginItemId),
      size: Value(size),
      sha256: Value(sha256),
      convertedVersion: Value(convertedVersion),
      wholeBookEstimate: Value(wholeBookEstimate),
      importedAt: Value(importedAt),
    );
  }

  factory CompanionTextRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return CompanionTextRow(
      id: serializer.fromJson<String>(json['id']),
      bookId: serializer.fromJson<String?>(json['bookId']),
      format: serializer.fromJson<String>(json['format']),
      title: serializer.fromJson<String>(json['title']),
      authors: serializer.fromJson<String>(json['authors']),
      language: serializer.fromJson<String?>(json['language']),
      sourceKind: serializer.fromJson<String>(json['sourceKind']),
      pluginId: serializer.fromJson<String?>(json['pluginId']),
      pluginItemId: serializer.fromJson<String?>(json['pluginItemId']),
      size: serializer.fromJson<int>(json['size']),
      sha256: serializer.fromJson<String>(json['sha256']),
      convertedVersion: serializer.fromJson<int>(json['convertedVersion']),
      wholeBookEstimate: serializer.fromJson<bool>(json['wholeBookEstimate']),
      importedAt: serializer.fromJson<DateTime>(json['importedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'bookId': serializer.toJson<String?>(bookId),
      'format': serializer.toJson<String>(format),
      'title': serializer.toJson<String>(title),
      'authors': serializer.toJson<String>(authors),
      'language': serializer.toJson<String?>(language),
      'sourceKind': serializer.toJson<String>(sourceKind),
      'pluginId': serializer.toJson<String?>(pluginId),
      'pluginItemId': serializer.toJson<String?>(pluginItemId),
      'size': serializer.toJson<int>(size),
      'sha256': serializer.toJson<String>(sha256),
      'convertedVersion': serializer.toJson<int>(convertedVersion),
      'wholeBookEstimate': serializer.toJson<bool>(wholeBookEstimate),
      'importedAt': serializer.toJson<DateTime>(importedAt),
    };
  }

  CompanionTextRow copyWith({
    String? id,
    Value<String?> bookId = const Value.absent(),
    String? format,
    String? title,
    String? authors,
    Value<String?> language = const Value.absent(),
    String? sourceKind,
    Value<String?> pluginId = const Value.absent(),
    Value<String?> pluginItemId = const Value.absent(),
    int? size,
    String? sha256,
    int? convertedVersion,
    bool? wholeBookEstimate,
    DateTime? importedAt,
  }) => CompanionTextRow(
    id: id ?? this.id,
    bookId: bookId.present ? bookId.value : this.bookId,
    format: format ?? this.format,
    title: title ?? this.title,
    authors: authors ?? this.authors,
    language: language.present ? language.value : this.language,
    sourceKind: sourceKind ?? this.sourceKind,
    pluginId: pluginId.present ? pluginId.value : this.pluginId,
    pluginItemId: pluginItemId.present ? pluginItemId.value : this.pluginItemId,
    size: size ?? this.size,
    sha256: sha256 ?? this.sha256,
    convertedVersion: convertedVersion ?? this.convertedVersion,
    wholeBookEstimate: wholeBookEstimate ?? this.wholeBookEstimate,
    importedAt: importedAt ?? this.importedAt,
  );
  CompanionTextRow copyWithCompanion(CompanionTextsCompanion data) {
    return CompanionTextRow(
      id: data.id.present ? data.id.value : this.id,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      format: data.format.present ? data.format.value : this.format,
      title: data.title.present ? data.title.value : this.title,
      authors: data.authors.present ? data.authors.value : this.authors,
      language: data.language.present ? data.language.value : this.language,
      sourceKind: data.sourceKind.present
          ? data.sourceKind.value
          : this.sourceKind,
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      pluginItemId: data.pluginItemId.present
          ? data.pluginItemId.value
          : this.pluginItemId,
      size: data.size.present ? data.size.value : this.size,
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      convertedVersion: data.convertedVersion.present
          ? data.convertedVersion.value
          : this.convertedVersion,
      wholeBookEstimate: data.wholeBookEstimate.present
          ? data.wholeBookEstimate.value
          : this.wholeBookEstimate,
      importedAt: data.importedAt.present
          ? data.importedAt.value
          : this.importedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('CompanionTextRow(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('format: $format, ')
          ..write('title: $title, ')
          ..write('authors: $authors, ')
          ..write('language: $language, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('pluginId: $pluginId, ')
          ..write('pluginItemId: $pluginItemId, ')
          ..write('size: $size, ')
          ..write('sha256: $sha256, ')
          ..write('convertedVersion: $convertedVersion, ')
          ..write('wholeBookEstimate: $wholeBookEstimate, ')
          ..write('importedAt: $importedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    bookId,
    format,
    title,
    authors,
    language,
    sourceKind,
    pluginId,
    pluginItemId,
    size,
    sha256,
    convertedVersion,
    wholeBookEstimate,
    importedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is CompanionTextRow &&
          other.id == this.id &&
          other.bookId == this.bookId &&
          other.format == this.format &&
          other.title == this.title &&
          other.authors == this.authors &&
          other.language == this.language &&
          other.sourceKind == this.sourceKind &&
          other.pluginId == this.pluginId &&
          other.pluginItemId == this.pluginItemId &&
          other.size == this.size &&
          other.sha256 == this.sha256 &&
          other.convertedVersion == this.convertedVersion &&
          other.wholeBookEstimate == this.wholeBookEstimate &&
          other.importedAt == this.importedAt);
}

class CompanionTextsCompanion extends UpdateCompanion<CompanionTextRow> {
  final Value<String> id;
  final Value<String?> bookId;
  final Value<String> format;
  final Value<String> title;
  final Value<String> authors;
  final Value<String?> language;
  final Value<String> sourceKind;
  final Value<String?> pluginId;
  final Value<String?> pluginItemId;
  final Value<int> size;
  final Value<String> sha256;
  final Value<int> convertedVersion;
  final Value<bool> wholeBookEstimate;
  final Value<DateTime> importedAt;
  final Value<int> rowid;
  const CompanionTextsCompanion({
    this.id = const Value.absent(),
    this.bookId = const Value.absent(),
    this.format = const Value.absent(),
    this.title = const Value.absent(),
    this.authors = const Value.absent(),
    this.language = const Value.absent(),
    this.sourceKind = const Value.absent(),
    this.pluginId = const Value.absent(),
    this.pluginItemId = const Value.absent(),
    this.size = const Value.absent(),
    this.sha256 = const Value.absent(),
    this.convertedVersion = const Value.absent(),
    this.wholeBookEstimate = const Value.absent(),
    this.importedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  CompanionTextsCompanion.insert({
    required String id,
    this.bookId = const Value.absent(),
    required String format,
    required String title,
    this.authors = const Value.absent(),
    this.language = const Value.absent(),
    required String sourceKind,
    this.pluginId = const Value.absent(),
    this.pluginItemId = const Value.absent(),
    required int size,
    required String sha256,
    required int convertedVersion,
    this.wholeBookEstimate = const Value.absent(),
    required DateTime importedAt,
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       format = Value(format),
       title = Value(title),
       sourceKind = Value(sourceKind),
       size = Value(size),
       sha256 = Value(sha256),
       convertedVersion = Value(convertedVersion),
       importedAt = Value(importedAt);
  static Insertable<CompanionTextRow> custom({
    Expression<String>? id,
    Expression<String>? bookId,
    Expression<String>? format,
    Expression<String>? title,
    Expression<String>? authors,
    Expression<String>? language,
    Expression<String>? sourceKind,
    Expression<String>? pluginId,
    Expression<String>? pluginItemId,
    Expression<int>? size,
    Expression<String>? sha256,
    Expression<int>? convertedVersion,
    Expression<bool>? wholeBookEstimate,
    Expression<DateTime>? importedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (bookId != null) 'book_id': bookId,
      if (format != null) 'format': format,
      if (title != null) 'title': title,
      if (authors != null) 'authors': authors,
      if (language != null) 'language': language,
      if (sourceKind != null) 'source_kind': sourceKind,
      if (pluginId != null) 'plugin_id': pluginId,
      if (pluginItemId != null) 'plugin_item_id': pluginItemId,
      if (size != null) 'size': size,
      if (sha256 != null) 'sha256': sha256,
      if (convertedVersion != null) 'converted_version': convertedVersion,
      if (wholeBookEstimate != null) 'whole_book_estimate': wholeBookEstimate,
      if (importedAt != null) 'imported_at': importedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  CompanionTextsCompanion copyWith({
    Value<String>? id,
    Value<String?>? bookId,
    Value<String>? format,
    Value<String>? title,
    Value<String>? authors,
    Value<String?>? language,
    Value<String>? sourceKind,
    Value<String?>? pluginId,
    Value<String?>? pluginItemId,
    Value<int>? size,
    Value<String>? sha256,
    Value<int>? convertedVersion,
    Value<bool>? wholeBookEstimate,
    Value<DateTime>? importedAt,
    Value<int>? rowid,
  }) {
    return CompanionTextsCompanion(
      id: id ?? this.id,
      bookId: bookId ?? this.bookId,
      format: format ?? this.format,
      title: title ?? this.title,
      authors: authors ?? this.authors,
      language: language ?? this.language,
      sourceKind: sourceKind ?? this.sourceKind,
      pluginId: pluginId ?? this.pluginId,
      pluginItemId: pluginItemId ?? this.pluginItemId,
      size: size ?? this.size,
      sha256: sha256 ?? this.sha256,
      convertedVersion: convertedVersion ?? this.convertedVersion,
      wholeBookEstimate: wholeBookEstimate ?? this.wholeBookEstimate,
      importedAt: importedAt ?? this.importedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (format.present) {
      map['format'] = Variable<String>(format.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (authors.present) {
      map['authors'] = Variable<String>(authors.value);
    }
    if (language.present) {
      map['language'] = Variable<String>(language.value);
    }
    if (sourceKind.present) {
      map['source_kind'] = Variable<String>(sourceKind.value);
    }
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (pluginItemId.present) {
      map['plugin_item_id'] = Variable<String>(pluginItemId.value);
    }
    if (size.present) {
      map['size'] = Variable<int>(size.value);
    }
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (convertedVersion.present) {
      map['converted_version'] = Variable<int>(convertedVersion.value);
    }
    if (wholeBookEstimate.present) {
      map['whole_book_estimate'] = Variable<bool>(wholeBookEstimate.value);
    }
    if (importedAt.present) {
      map['imported_at'] = Variable<DateTime>(importedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('CompanionTextsCompanion(')
          ..write('id: $id, ')
          ..write('bookId: $bookId, ')
          ..write('format: $format, ')
          ..write('title: $title, ')
          ..write('authors: $authors, ')
          ..write('language: $language, ')
          ..write('sourceKind: $sourceKind, ')
          ..write('pluginId: $pluginId, ')
          ..write('pluginItemId: $pluginItemId, ')
          ..write('size: $size, ')
          ..write('sha256: $sha256, ')
          ..write('convertedVersion: $convertedVersion, ')
          ..write('wholeBookEstimate: $wholeBookEstimate, ')
          ..write('importedAt: $importedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TextChapterMatchesTable extends TextChapterMatches
    with TableInfo<$TextChapterMatchesTable, TextChapterMatchRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TextChapterMatchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _audioChapterIndexMeta = const VerificationMeta(
    'audioChapterIndex',
  );
  @override
  late final GeneratedColumn<int> audioChapterIndex = GeneratedColumn<int>(
    'audio_chapter_index',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"audio_chapter_index" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _textChapterIndexMeta = const VerificationMeta(
    'textChapterIndex',
  );
  @override
  late final GeneratedColumn<int> textChapterIndex = GeneratedColumn<int>(
    'text_chapter_index',
    aliasedName,
    true,
    check: () => const CustomExpression<bool>(
      '"text_chapter_index" IS NULL OR "text_chapter_index" >= 0',
    ),
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originMeta = const VerificationMeta('origin');
  @override
  late final GeneratedColumn<String> origin = GeneratedColumn<String>(
    'origin',
    aliasedName,
    false,
    check: () =>
        const CustomExpression<bool>("\"origin\" IN ('auto', 'manual')"),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _confidenceMeta = const VerificationMeta(
    'confidence',
  );
  @override
  late final GeneratedColumn<double> confidence = GeneratedColumn<double>(
    'confidence',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"confidence" BETWEEN 0 AND 1'),
    type: DriftSqlType.double,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    audioChapterIndex,
    textChapterIndex,
    origin,
    confidence,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'text_chapter_matches';
  @override
  VerificationContext validateIntegrity(
    Insertable<TextChapterMatchRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('audio_chapter_index')) {
      context.handle(
        _audioChapterIndexMeta,
        audioChapterIndex.isAcceptableOrUnknown(
          data['audio_chapter_index']!,
          _audioChapterIndexMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_audioChapterIndexMeta);
    }
    if (data.containsKey('text_chapter_index')) {
      context.handle(
        _textChapterIndexMeta,
        textChapterIndex.isAcceptableOrUnknown(
          data['text_chapter_index']!,
          _textChapterIndexMeta,
        ),
      );
    }
    if (data.containsKey('origin')) {
      context.handle(
        _originMeta,
        origin.isAcceptableOrUnknown(data['origin']!, _originMeta),
      );
    } else if (isInserting) {
      context.missing(_originMeta);
    }
    if (data.containsKey('confidence')) {
      context.handle(
        _confidenceMeta,
        confidence.isAcceptableOrUnknown(data['confidence']!, _confidenceMeta),
      );
    } else if (isInserting) {
      context.missing(_confidenceMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, audioChapterIndex};
  @override
  TextChapterMatchRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TextChapterMatchRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      audioChapterIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}audio_chapter_index'],
      )!,
      textChapterIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}text_chapter_index'],
      ),
      origin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin'],
      )!,
      confidence: attachedDatabase.typeMapping.read(
        DriftSqlType.double,
        data['${effectivePrefix}confidence'],
      )!,
    );
  }

  @override
  $TextChapterMatchesTable createAlias(String alias) {
    return $TextChapterMatchesTable(attachedDatabase, alias);
  }
}

class TextChapterMatchRow extends DataClass
    implements Insertable<TextChapterMatchRow> {
  /// The audiobook.
  final String bookId;

  /// Zero-based audio chapter index.
  final int audioChapterIndex;

  /// Zero-based text chapter index; null when the chapter has no text.
  final int? textChapterIndex;

  /// `auto` (matcher) or `manual` (the user's choice).
  final String origin;

  /// Match confidence from 0 to 1.
  final double confidence;
  const TextChapterMatchRow({
    required this.bookId,
    required this.audioChapterIndex,
    this.textChapterIndex,
    required this.origin,
    required this.confidence,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['audio_chapter_index'] = Variable<int>(audioChapterIndex);
    if (!nullToAbsent || textChapterIndex != null) {
      map['text_chapter_index'] = Variable<int>(textChapterIndex);
    }
    map['origin'] = Variable<String>(origin);
    map['confidence'] = Variable<double>(confidence);
    return map;
  }

  TextChapterMatchesCompanion toCompanion(bool nullToAbsent) {
    return TextChapterMatchesCompanion(
      bookId: Value(bookId),
      audioChapterIndex: Value(audioChapterIndex),
      textChapterIndex: textChapterIndex == null && nullToAbsent
          ? const Value.absent()
          : Value(textChapterIndex),
      origin: Value(origin),
      confidence: Value(confidence),
    );
  }

  factory TextChapterMatchRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TextChapterMatchRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      audioChapterIndex: serializer.fromJson<int>(json['audioChapterIndex']),
      textChapterIndex: serializer.fromJson<int?>(json['textChapterIndex']),
      origin: serializer.fromJson<String>(json['origin']),
      confidence: serializer.fromJson<double>(json['confidence']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'audioChapterIndex': serializer.toJson<int>(audioChapterIndex),
      'textChapterIndex': serializer.toJson<int?>(textChapterIndex),
      'origin': serializer.toJson<String>(origin),
      'confidence': serializer.toJson<double>(confidence),
    };
  }

  TextChapterMatchRow copyWith({
    String? bookId,
    int? audioChapterIndex,
    Value<int?> textChapterIndex = const Value.absent(),
    String? origin,
    double? confidence,
  }) => TextChapterMatchRow(
    bookId: bookId ?? this.bookId,
    audioChapterIndex: audioChapterIndex ?? this.audioChapterIndex,
    textChapterIndex: textChapterIndex.present
        ? textChapterIndex.value
        : this.textChapterIndex,
    origin: origin ?? this.origin,
    confidence: confidence ?? this.confidence,
  );
  TextChapterMatchRow copyWithCompanion(TextChapterMatchesCompanion data) {
    return TextChapterMatchRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      audioChapterIndex: data.audioChapterIndex.present
          ? data.audioChapterIndex.value
          : this.audioChapterIndex,
      textChapterIndex: data.textChapterIndex.present
          ? data.textChapterIndex.value
          : this.textChapterIndex,
      origin: data.origin.present ? data.origin.value : this.origin,
      confidence: data.confidence.present
          ? data.confidence.value
          : this.confidence,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TextChapterMatchRow(')
          ..write('bookId: $bookId, ')
          ..write('audioChapterIndex: $audioChapterIndex, ')
          ..write('textChapterIndex: $textChapterIndex, ')
          ..write('origin: $origin, ')
          ..write('confidence: $confidence')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    audioChapterIndex,
    textChapterIndex,
    origin,
    confidence,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TextChapterMatchRow &&
          other.bookId == this.bookId &&
          other.audioChapterIndex == this.audioChapterIndex &&
          other.textChapterIndex == this.textChapterIndex &&
          other.origin == this.origin &&
          other.confidence == this.confidence);
}

class TextChapterMatchesCompanion extends UpdateCompanion<TextChapterMatchRow> {
  final Value<String> bookId;
  final Value<int> audioChapterIndex;
  final Value<int?> textChapterIndex;
  final Value<String> origin;
  final Value<double> confidence;
  final Value<int> rowid;
  const TextChapterMatchesCompanion({
    this.bookId = const Value.absent(),
    this.audioChapterIndex = const Value.absent(),
    this.textChapterIndex = const Value.absent(),
    this.origin = const Value.absent(),
    this.confidence = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TextChapterMatchesCompanion.insert({
    required String bookId,
    required int audioChapterIndex,
    this.textChapterIndex = const Value.absent(),
    required String origin,
    required double confidence,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       audioChapterIndex = Value(audioChapterIndex),
       origin = Value(origin),
       confidence = Value(confidence);
  static Insertable<TextChapterMatchRow> custom({
    Expression<String>? bookId,
    Expression<int>? audioChapterIndex,
    Expression<int>? textChapterIndex,
    Expression<String>? origin,
    Expression<double>? confidence,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (audioChapterIndex != null) 'audio_chapter_index': audioChapterIndex,
      if (textChapterIndex != null) 'text_chapter_index': textChapterIndex,
      if (origin != null) 'origin': origin,
      if (confidence != null) 'confidence': confidence,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TextChapterMatchesCompanion copyWith({
    Value<String>? bookId,
    Value<int>? audioChapterIndex,
    Value<int?>? textChapterIndex,
    Value<String>? origin,
    Value<double>? confidence,
    Value<int>? rowid,
  }) {
    return TextChapterMatchesCompanion(
      bookId: bookId ?? this.bookId,
      audioChapterIndex: audioChapterIndex ?? this.audioChapterIndex,
      textChapterIndex: textChapterIndex ?? this.textChapterIndex,
      origin: origin ?? this.origin,
      confidence: confidence ?? this.confidence,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (audioChapterIndex.present) {
      map['audio_chapter_index'] = Variable<int>(audioChapterIndex.value);
    }
    if (textChapterIndex.present) {
      map['text_chapter_index'] = Variable<int>(textChapterIndex.value);
    }
    if (origin.present) {
      map['origin'] = Variable<String>(origin.value);
    }
    if (confidence.present) {
      map['confidence'] = Variable<double>(confidence.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TextChapterMatchesCompanion(')
          ..write('bookId: $bookId, ')
          ..write('audioChapterIndex: $audioChapterIndex, ')
          ..write('textChapterIndex: $textChapterIndex, ')
          ..write('origin: $origin, ')
          ..write('confidence: $confidence, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TextReadingPositionsTable extends TextReadingPositions
    with TableInfo<$TextReadingPositionsTable, TextReadingPositionRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TextReadingPositionsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _textChapterMeta = const VerificationMeta(
    'textChapter',
  );
  @override
  late final GeneratedColumn<int> textChapter = GeneratedColumn<int>(
    'text_chapter',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"text_chapter" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _blockIndexMeta = const VerificationMeta(
    'blockIndex',
  );
  @override
  late final GeneratedColumn<int> blockIndex = GeneratedColumn<int>(
    'block_index',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"block_index" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _charOffsetMeta = const VerificationMeta(
    'charOffset',
  );
  @override
  late final GeneratedColumn<int> charOffset = GeneratedColumn<int>(
    'char_offset',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"char_offset" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<DateTime> updatedAt = GeneratedColumn<DateTime>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    textChapter,
    blockIndex,
    charOffset,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'text_reading_positions';
  @override
  VerificationContext validateIntegrity(
    Insertable<TextReadingPositionRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('text_chapter')) {
      context.handle(
        _textChapterMeta,
        textChapter.isAcceptableOrUnknown(
          data['text_chapter']!,
          _textChapterMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_textChapterMeta);
    }
    if (data.containsKey('block_index')) {
      context.handle(
        _blockIndexMeta,
        blockIndex.isAcceptableOrUnknown(data['block_index']!, _blockIndexMeta),
      );
    } else if (isInserting) {
      context.missing(_blockIndexMeta);
    }
    if (data.containsKey('char_offset')) {
      context.handle(
        _charOffsetMeta,
        charOffset.isAcceptableOrUnknown(data['char_offset']!, _charOffsetMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  TextReadingPositionRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TextReadingPositionRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      textChapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}text_chapter'],
      )!,
      blockIndex: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}block_index'],
      )!,
      charOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}char_offset'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $TextReadingPositionsTable createAlias(String alias) {
    return $TextReadingPositionsTable(attachedDatabase, alias);
  }
}

class TextReadingPositionRow extends DataClass
    implements Insertable<TextReadingPositionRow> {
  /// The audiobook.
  final String bookId;

  /// Zero-based text chapter.
  final int textChapter;

  /// Zero-based block within the chapter.
  final int blockIndex;

  /// Character offset within the block.
  final int charOffset;

  /// When the position was saved.
  final DateTime updatedAt;
  const TextReadingPositionRow({
    required this.bookId,
    required this.textChapter,
    required this.blockIndex,
    required this.charOffset,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['text_chapter'] = Variable<int>(textChapter);
    map['block_index'] = Variable<int>(blockIndex);
    map['char_offset'] = Variable<int>(charOffset);
    map['updated_at'] = Variable<DateTime>(updatedAt);
    return map;
  }

  TextReadingPositionsCompanion toCompanion(bool nullToAbsent) {
    return TextReadingPositionsCompanion(
      bookId: Value(bookId),
      textChapter: Value(textChapter),
      blockIndex: Value(blockIndex),
      charOffset: Value(charOffset),
      updatedAt: Value(updatedAt),
    );
  }

  factory TextReadingPositionRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TextReadingPositionRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      textChapter: serializer.fromJson<int>(json['textChapter']),
      blockIndex: serializer.fromJson<int>(json['blockIndex']),
      charOffset: serializer.fromJson<int>(json['charOffset']),
      updatedAt: serializer.fromJson<DateTime>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'textChapter': serializer.toJson<int>(textChapter),
      'blockIndex': serializer.toJson<int>(blockIndex),
      'charOffset': serializer.toJson<int>(charOffset),
      'updatedAt': serializer.toJson<DateTime>(updatedAt),
    };
  }

  TextReadingPositionRow copyWith({
    String? bookId,
    int? textChapter,
    int? blockIndex,
    int? charOffset,
    DateTime? updatedAt,
  }) => TextReadingPositionRow(
    bookId: bookId ?? this.bookId,
    textChapter: textChapter ?? this.textChapter,
    blockIndex: blockIndex ?? this.blockIndex,
    charOffset: charOffset ?? this.charOffset,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  TextReadingPositionRow copyWithCompanion(TextReadingPositionsCompanion data) {
    return TextReadingPositionRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      textChapter: data.textChapter.present
          ? data.textChapter.value
          : this.textChapter,
      blockIndex: data.blockIndex.present
          ? data.blockIndex.value
          : this.blockIndex,
      charOffset: data.charOffset.present
          ? data.charOffset.value
          : this.charOffset,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TextReadingPositionRow(')
          ..write('bookId: $bookId, ')
          ..write('textChapter: $textChapter, ')
          ..write('blockIndex: $blockIndex, ')
          ..write('charOffset: $charOffset, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(bookId, textChapter, blockIndex, charOffset, updatedAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TextReadingPositionRow &&
          other.bookId == this.bookId &&
          other.textChapter == this.textChapter &&
          other.blockIndex == this.blockIndex &&
          other.charOffset == this.charOffset &&
          other.updatedAt == this.updatedAt);
}

class TextReadingPositionsCompanion
    extends UpdateCompanion<TextReadingPositionRow> {
  final Value<String> bookId;
  final Value<int> textChapter;
  final Value<int> blockIndex;
  final Value<int> charOffset;
  final Value<DateTime> updatedAt;
  final Value<int> rowid;
  const TextReadingPositionsCompanion({
    this.bookId = const Value.absent(),
    this.textChapter = const Value.absent(),
    this.blockIndex = const Value.absent(),
    this.charOffset = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TextReadingPositionsCompanion.insert({
    required String bookId,
    required int textChapter,
    required int blockIndex,
    this.charOffset = const Value.absent(),
    required DateTime updatedAt,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       textChapter = Value(textChapter),
       blockIndex = Value(blockIndex),
       updatedAt = Value(updatedAt);
  static Insertable<TextReadingPositionRow> custom({
    Expression<String>? bookId,
    Expression<int>? textChapter,
    Expression<int>? blockIndex,
    Expression<int>? charOffset,
    Expression<DateTime>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (textChapter != null) 'text_chapter': textChapter,
      if (blockIndex != null) 'block_index': blockIndex,
      if (charOffset != null) 'char_offset': charOffset,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TextReadingPositionsCompanion copyWith({
    Value<String>? bookId,
    Value<int>? textChapter,
    Value<int>? blockIndex,
    Value<int>? charOffset,
    Value<DateTime>? updatedAt,
    Value<int>? rowid,
  }) {
    return TextReadingPositionsCompanion(
      bookId: bookId ?? this.bookId,
      textChapter: textChapter ?? this.textChapter,
      blockIndex: blockIndex ?? this.blockIndex,
      charOffset: charOffset ?? this.charOffset,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (textChapter.present) {
      map['text_chapter'] = Variable<int>(textChapter.value);
    }
    if (blockIndex.present) {
      map['block_index'] = Variable<int>(blockIndex.value);
    }
    if (charOffset.present) {
      map['char_offset'] = Variable<int>(charOffset.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<DateTime>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TextReadingPositionsCompanion(')
          ..write('bookId: $bookId, ')
          ..write('textChapter: $textChapter, ')
          ..write('blockIndex: $blockIndex, ')
          ..write('charOffset: $charOffset, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TextCorrectionPointsTable extends TextCorrectionPoints
    with TableInfo<$TextCorrectionPointsTable, TextCorrectionPointRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TextCorrectionPointsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _audioChapterIdMeta = const VerificationMeta(
    'audioChapterId',
  );
  @override
  late final GeneratedColumn<String> audioChapterId = GeneratedColumn<String>(
    'audio_chapter_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _audioMsMeta = const VerificationMeta(
    'audioMs',
  );
  @override
  late final GeneratedColumn<int> audioMs = GeneratedColumn<int>(
    'audio_ms',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"audio_ms" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _textBlockMeta = const VerificationMeta(
    'textBlock',
  );
  @override
  late final GeneratedColumn<int> textBlock = GeneratedColumn<int>(
    'text_block',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"text_block" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wordOffsetMeta = const VerificationMeta(
    'wordOffset',
  );
  @override
  late final GeneratedColumn<int> wordOffset = GeneratedColumn<int>(
    'word_offset',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"word_offset" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    audioChapterId,
    audioMs,
    textBlock,
    wordOffset,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'text_correction_points';
  @override
  VerificationContext validateIntegrity(
    Insertable<TextCorrectionPointRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('audio_chapter_id')) {
      context.handle(
        _audioChapterIdMeta,
        audioChapterId.isAcceptableOrUnknown(
          data['audio_chapter_id']!,
          _audioChapterIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_audioChapterIdMeta);
    }
    if (data.containsKey('audio_ms')) {
      context.handle(
        _audioMsMeta,
        audioMs.isAcceptableOrUnknown(data['audio_ms']!, _audioMsMeta),
      );
    } else if (isInserting) {
      context.missing(_audioMsMeta);
    }
    if (data.containsKey('text_block')) {
      context.handle(
        _textBlockMeta,
        textBlock.isAcceptableOrUnknown(data['text_block']!, _textBlockMeta),
      );
    } else if (isInserting) {
      context.missing(_textBlockMeta);
    }
    if (data.containsKey('word_offset')) {
      context.handle(
        _wordOffsetMeta,
        wordOffset.isAcceptableOrUnknown(data['word_offset']!, _wordOffsetMeta),
      );
    } else if (isInserting) {
      context.missing(_wordOffsetMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, audioChapterId, audioMs};
  @override
  TextCorrectionPointRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TextCorrectionPointRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      audioChapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audio_chapter_id'],
      )!,
      audioMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}audio_ms'],
      )!,
      textBlock: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}text_block'],
      )!,
      wordOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}word_offset'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $TextCorrectionPointsTable createAlias(String alias) {
    return $TextCorrectionPointsTable(attachedDatabase, alias);
  }
}

class TextCorrectionPointRow extends DataClass
    implements Insertable<TextCorrectionPointRow> {
  /// The audiobook.
  final String bookId;

  /// The audio chapter's id.
  final String audioChapterId;

  /// Audio position inside the chapter, in milliseconds.
  final int audioMs;

  /// Zero-based text block holding the word.
  final int textBlock;

  /// Word offset inside the chapter.
  final int wordOffset;

  /// When the correction was made.
  final DateTime createdAt;
  const TextCorrectionPointRow({
    required this.bookId,
    required this.audioChapterId,
    required this.audioMs,
    required this.textBlock,
    required this.wordOffset,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['audio_chapter_id'] = Variable<String>(audioChapterId);
    map['audio_ms'] = Variable<int>(audioMs);
    map['text_block'] = Variable<int>(textBlock);
    map['word_offset'] = Variable<int>(wordOffset);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  TextCorrectionPointsCompanion toCompanion(bool nullToAbsent) {
    return TextCorrectionPointsCompanion(
      bookId: Value(bookId),
      audioChapterId: Value(audioChapterId),
      audioMs: Value(audioMs),
      textBlock: Value(textBlock),
      wordOffset: Value(wordOffset),
      createdAt: Value(createdAt),
    );
  }

  factory TextCorrectionPointRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TextCorrectionPointRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      audioChapterId: serializer.fromJson<String>(json['audioChapterId']),
      audioMs: serializer.fromJson<int>(json['audioMs']),
      textBlock: serializer.fromJson<int>(json['textBlock']),
      wordOffset: serializer.fromJson<int>(json['wordOffset']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'audioChapterId': serializer.toJson<String>(audioChapterId),
      'audioMs': serializer.toJson<int>(audioMs),
      'textBlock': serializer.toJson<int>(textBlock),
      'wordOffset': serializer.toJson<int>(wordOffset),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  TextCorrectionPointRow copyWith({
    String? bookId,
    String? audioChapterId,
    int? audioMs,
    int? textBlock,
    int? wordOffset,
    DateTime? createdAt,
  }) => TextCorrectionPointRow(
    bookId: bookId ?? this.bookId,
    audioChapterId: audioChapterId ?? this.audioChapterId,
    audioMs: audioMs ?? this.audioMs,
    textBlock: textBlock ?? this.textBlock,
    wordOffset: wordOffset ?? this.wordOffset,
    createdAt: createdAt ?? this.createdAt,
  );
  TextCorrectionPointRow copyWithCompanion(TextCorrectionPointsCompanion data) {
    return TextCorrectionPointRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      audioChapterId: data.audioChapterId.present
          ? data.audioChapterId.value
          : this.audioChapterId,
      audioMs: data.audioMs.present ? data.audioMs.value : this.audioMs,
      textBlock: data.textBlock.present ? data.textBlock.value : this.textBlock,
      wordOffset: data.wordOffset.present
          ? data.wordOffset.value
          : this.wordOffset,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TextCorrectionPointRow(')
          ..write('bookId: $bookId, ')
          ..write('audioChapterId: $audioChapterId, ')
          ..write('audioMs: $audioMs, ')
          ..write('textBlock: $textBlock, ')
          ..write('wordOffset: $wordOffset, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    audioChapterId,
    audioMs,
    textBlock,
    wordOffset,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TextCorrectionPointRow &&
          other.bookId == this.bookId &&
          other.audioChapterId == this.audioChapterId &&
          other.audioMs == this.audioMs &&
          other.textBlock == this.textBlock &&
          other.wordOffset == this.wordOffset &&
          other.createdAt == this.createdAt);
}

class TextCorrectionPointsCompanion
    extends UpdateCompanion<TextCorrectionPointRow> {
  final Value<String> bookId;
  final Value<String> audioChapterId;
  final Value<int> audioMs;
  final Value<int> textBlock;
  final Value<int> wordOffset;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const TextCorrectionPointsCompanion({
    this.bookId = const Value.absent(),
    this.audioChapterId = const Value.absent(),
    this.audioMs = const Value.absent(),
    this.textBlock = const Value.absent(),
    this.wordOffset = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TextCorrectionPointsCompanion.insert({
    required String bookId,
    required String audioChapterId,
    required int audioMs,
    required int textBlock,
    required int wordOffset,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       audioChapterId = Value(audioChapterId),
       audioMs = Value(audioMs),
       textBlock = Value(textBlock),
       wordOffset = Value(wordOffset),
       createdAt = Value(createdAt);
  static Insertable<TextCorrectionPointRow> custom({
    Expression<String>? bookId,
    Expression<String>? audioChapterId,
    Expression<int>? audioMs,
    Expression<int>? textBlock,
    Expression<int>? wordOffset,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (audioChapterId != null) 'audio_chapter_id': audioChapterId,
      if (audioMs != null) 'audio_ms': audioMs,
      if (textBlock != null) 'text_block': textBlock,
      if (wordOffset != null) 'word_offset': wordOffset,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TextCorrectionPointsCompanion copyWith({
    Value<String>? bookId,
    Value<String>? audioChapterId,
    Value<int>? audioMs,
    Value<int>? textBlock,
    Value<int>? wordOffset,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return TextCorrectionPointsCompanion(
      bookId: bookId ?? this.bookId,
      audioChapterId: audioChapterId ?? this.audioChapterId,
      audioMs: audioMs ?? this.audioMs,
      textBlock: textBlock ?? this.textBlock,
      wordOffset: wordOffset ?? this.wordOffset,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (audioChapterId.present) {
      map['audio_chapter_id'] = Variable<String>(audioChapterId.value);
    }
    if (audioMs.present) {
      map['audio_ms'] = Variable<int>(audioMs.value);
    }
    if (textBlock.present) {
      map['text_block'] = Variable<int>(textBlock.value);
    }
    if (wordOffset.present) {
      map['word_offset'] = Variable<int>(wordOffset.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TextCorrectionPointsCompanion(')
          ..write('bookId: $bookId, ')
          ..write('audioChapterId: $audioChapterId, ')
          ..write('audioMs: $audioMs, ')
          ..write('textBlock: $textBlock, ')
          ..write('wordOffset: $wordOffset, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $TextHeardPointsTable extends TextHeardPoints
    with TableInfo<$TextHeardPointsTable, TextHeardPointRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $TextHeardPointsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _audioChapterIdMeta = const VerificationMeta(
    'audioChapterId',
  );
  @override
  late final GeneratedColumn<String> audioChapterId = GeneratedColumn<String>(
    'audio_chapter_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _audioMsMeta = const VerificationMeta(
    'audioMs',
  );
  @override
  late final GeneratedColumn<int> audioMs = GeneratedColumn<int>(
    'audio_ms',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"audio_ms" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _textBlockMeta = const VerificationMeta(
    'textBlock',
  );
  @override
  late final GeneratedColumn<int> textBlock = GeneratedColumn<int>(
    'text_block',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"text_block" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _wordOffsetMeta = const VerificationMeta(
    'wordOffset',
  );
  @override
  late final GeneratedColumn<int> wordOffset = GeneratedColumn<int>(
    'word_offset',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"word_offset" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    audioChapterId,
    audioMs,
    textBlock,
    wordOffset,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'text_heard_points';
  @override
  VerificationContext validateIntegrity(
    Insertable<TextHeardPointRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('audio_chapter_id')) {
      context.handle(
        _audioChapterIdMeta,
        audioChapterId.isAcceptableOrUnknown(
          data['audio_chapter_id']!,
          _audioChapterIdMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_audioChapterIdMeta);
    }
    if (data.containsKey('audio_ms')) {
      context.handle(
        _audioMsMeta,
        audioMs.isAcceptableOrUnknown(data['audio_ms']!, _audioMsMeta),
      );
    } else if (isInserting) {
      context.missing(_audioMsMeta);
    }
    if (data.containsKey('text_block')) {
      context.handle(
        _textBlockMeta,
        textBlock.isAcceptableOrUnknown(data['text_block']!, _textBlockMeta),
      );
    } else if (isInserting) {
      context.missing(_textBlockMeta);
    }
    if (data.containsKey('word_offset')) {
      context.handle(
        _wordOffsetMeta,
        wordOffset.isAcceptableOrUnknown(data['word_offset']!, _wordOffsetMeta),
      );
    } else if (isInserting) {
      context.missing(_wordOffsetMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, audioChapterId, audioMs};
  @override
  TextHeardPointRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return TextHeardPointRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      audioChapterId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audio_chapter_id'],
      )!,
      audioMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}audio_ms'],
      )!,
      textBlock: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}text_block'],
      )!,
      wordOffset: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}word_offset'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $TextHeardPointsTable createAlias(String alias) {
    return $TextHeardPointsTable(attachedDatabase, alias);
  }
}

class TextHeardPointRow extends DataClass
    implements Insertable<TextHeardPointRow> {
  /// The audiobook.
  final String bookId;

  /// The audio chapter's id, as in [TextCorrectionPoints].
  final String audioChapterId;

  /// Audio position inside the chapter, in milliseconds.
  final int audioMs;

  /// Zero-based text block holding the word.
  final int textBlock;

  /// Word offset inside the chapter.
  final int wordOffset;

  /// When the place was found.
  final DateTime createdAt;
  const TextHeardPointRow({
    required this.bookId,
    required this.audioChapterId,
    required this.audioMs,
    required this.textBlock,
    required this.wordOffset,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['audio_chapter_id'] = Variable<String>(audioChapterId);
    map['audio_ms'] = Variable<int>(audioMs);
    map['text_block'] = Variable<int>(textBlock);
    map['word_offset'] = Variable<int>(wordOffset);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  TextHeardPointsCompanion toCompanion(bool nullToAbsent) {
    return TextHeardPointsCompanion(
      bookId: Value(bookId),
      audioChapterId: Value(audioChapterId),
      audioMs: Value(audioMs),
      textBlock: Value(textBlock),
      wordOffset: Value(wordOffset),
      createdAt: Value(createdAt),
    );
  }

  factory TextHeardPointRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return TextHeardPointRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      audioChapterId: serializer.fromJson<String>(json['audioChapterId']),
      audioMs: serializer.fromJson<int>(json['audioMs']),
      textBlock: serializer.fromJson<int>(json['textBlock']),
      wordOffset: serializer.fromJson<int>(json['wordOffset']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'audioChapterId': serializer.toJson<String>(audioChapterId),
      'audioMs': serializer.toJson<int>(audioMs),
      'textBlock': serializer.toJson<int>(textBlock),
      'wordOffset': serializer.toJson<int>(wordOffset),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  TextHeardPointRow copyWith({
    String? bookId,
    String? audioChapterId,
    int? audioMs,
    int? textBlock,
    int? wordOffset,
    DateTime? createdAt,
  }) => TextHeardPointRow(
    bookId: bookId ?? this.bookId,
    audioChapterId: audioChapterId ?? this.audioChapterId,
    audioMs: audioMs ?? this.audioMs,
    textBlock: textBlock ?? this.textBlock,
    wordOffset: wordOffset ?? this.wordOffset,
    createdAt: createdAt ?? this.createdAt,
  );
  TextHeardPointRow copyWithCompanion(TextHeardPointsCompanion data) {
    return TextHeardPointRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      audioChapterId: data.audioChapterId.present
          ? data.audioChapterId.value
          : this.audioChapterId,
      audioMs: data.audioMs.present ? data.audioMs.value : this.audioMs,
      textBlock: data.textBlock.present ? data.textBlock.value : this.textBlock,
      wordOffset: data.wordOffset.present
          ? data.wordOffset.value
          : this.wordOffset,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('TextHeardPointRow(')
          ..write('bookId: $bookId, ')
          ..write('audioChapterId: $audioChapterId, ')
          ..write('audioMs: $audioMs, ')
          ..write('textBlock: $textBlock, ')
          ..write('wordOffset: $wordOffset, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    audioChapterId,
    audioMs,
    textBlock,
    wordOffset,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is TextHeardPointRow &&
          other.bookId == this.bookId &&
          other.audioChapterId == this.audioChapterId &&
          other.audioMs == this.audioMs &&
          other.textBlock == this.textBlock &&
          other.wordOffset == this.wordOffset &&
          other.createdAt == this.createdAt);
}

class TextHeardPointsCompanion extends UpdateCompanion<TextHeardPointRow> {
  final Value<String> bookId;
  final Value<String> audioChapterId;
  final Value<int> audioMs;
  final Value<int> textBlock;
  final Value<int> wordOffset;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const TextHeardPointsCompanion({
    this.bookId = const Value.absent(),
    this.audioChapterId = const Value.absent(),
    this.audioMs = const Value.absent(),
    this.textBlock = const Value.absent(),
    this.wordOffset = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  TextHeardPointsCompanion.insert({
    required String bookId,
    required String audioChapterId,
    required int audioMs,
    required int textBlock,
    required int wordOffset,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       audioChapterId = Value(audioChapterId),
       audioMs = Value(audioMs),
       textBlock = Value(textBlock),
       wordOffset = Value(wordOffset),
       createdAt = Value(createdAt);
  static Insertable<TextHeardPointRow> custom({
    Expression<String>? bookId,
    Expression<String>? audioChapterId,
    Expression<int>? audioMs,
    Expression<int>? textBlock,
    Expression<int>? wordOffset,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (audioChapterId != null) 'audio_chapter_id': audioChapterId,
      if (audioMs != null) 'audio_ms': audioMs,
      if (textBlock != null) 'text_block': textBlock,
      if (wordOffset != null) 'word_offset': wordOffset,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  TextHeardPointsCompanion copyWith({
    Value<String>? bookId,
    Value<String>? audioChapterId,
    Value<int>? audioMs,
    Value<int>? textBlock,
    Value<int>? wordOffset,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return TextHeardPointsCompanion(
      bookId: bookId ?? this.bookId,
      audioChapterId: audioChapterId ?? this.audioChapterId,
      audioMs: audioMs ?? this.audioMs,
      textBlock: textBlock ?? this.textBlock,
      wordOffset: wordOffset ?? this.wordOffset,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (audioChapterId.present) {
      map['audio_chapter_id'] = Variable<String>(audioChapterId.value);
    }
    if (audioMs.present) {
      map['audio_ms'] = Variable<int>(audioMs.value);
    }
    if (textBlock.present) {
      map['text_block'] = Variable<int>(textBlock.value);
    }
    if (wordOffset.present) {
      map['word_offset'] = Variable<int>(wordOffset.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('TextHeardPointsCompanion(')
          ..write('bookId: $bookId, ')
          ..write('audioChapterId: $audioChapterId, ')
          ..write('audioMs: $audioMs, ')
          ..write('textBlock: $textBlock, ')
          ..write('wordOffset: $wordOffset, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $RecentSearchesTable extends RecentSearches
    with TableInfo<$RecentSearchesTable, RecentSearchRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $RecentSearchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _foldKeyMeta = const VerificationMeta(
    'foldKey',
  );
  @override
  late final GeneratedColumn<String> foldKey = GeneratedColumn<String>(
    'fold_key',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _queryMeta = const VerificationMeta('query');
  @override
  late final GeneratedColumn<String> query = GeneratedColumn<String>(
    'query',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _lastUsedMeta = const VerificationMeta(
    'lastUsed',
  );
  @override
  late final GeneratedColumn<int> lastUsed = GeneratedColumn<int>(
    'last_used',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [foldKey, query, lastUsed];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'recent_searches';
  @override
  VerificationContext validateIntegrity(
    Insertable<RecentSearchRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('fold_key')) {
      context.handle(
        _foldKeyMeta,
        foldKey.isAcceptableOrUnknown(data['fold_key']!, _foldKeyMeta),
      );
    } else if (isInserting) {
      context.missing(_foldKeyMeta);
    }
    if (data.containsKey('query')) {
      context.handle(
        _queryMeta,
        query.isAcceptableOrUnknown(data['query']!, _queryMeta),
      );
    } else if (isInserting) {
      context.missing(_queryMeta);
    }
    if (data.containsKey('last_used')) {
      context.handle(
        _lastUsedMeta,
        lastUsed.isAcceptableOrUnknown(data['last_used']!, _lastUsedMeta),
      );
    } else if (isInserting) {
      context.missing(_lastUsedMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {foldKey};
  @override
  RecentSearchRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return RecentSearchRow(
      foldKey: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fold_key'],
      )!,
      query: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}query'],
      )!,
      lastUsed: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}last_used'],
      )!,
    );
  }

  @override
  $RecentSearchesTable createAlias(String alias) {
    return $RecentSearchesTable(attachedDatabase, alias);
  }
}

class RecentSearchRow extends DataClass implements Insertable<RecentSearchRow> {
  /// The normalised query, lower-cased: the dedupe key.
  final String foldKey;

  /// The query as the user last typed it, after normalisation.
  final String query;

  /// When it was last run, in microseconds since the epoch (UTC). Strictly
  /// increasing across rows so the order is never a tie.
  final int lastUsed;
  const RecentSearchRow({
    required this.foldKey,
    required this.query,
    required this.lastUsed,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['fold_key'] = Variable<String>(foldKey);
    map['query'] = Variable<String>(query);
    map['last_used'] = Variable<int>(lastUsed);
    return map;
  }

  RecentSearchesCompanion toCompanion(bool nullToAbsent) {
    return RecentSearchesCompanion(
      foldKey: Value(foldKey),
      query: Value(query),
      lastUsed: Value(lastUsed),
    );
  }

  factory RecentSearchRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return RecentSearchRow(
      foldKey: serializer.fromJson<String>(json['foldKey']),
      query: serializer.fromJson<String>(json['query']),
      lastUsed: serializer.fromJson<int>(json['lastUsed']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'foldKey': serializer.toJson<String>(foldKey),
      'query': serializer.toJson<String>(query),
      'lastUsed': serializer.toJson<int>(lastUsed),
    };
  }

  RecentSearchRow copyWith({String? foldKey, String? query, int? lastUsed}) =>
      RecentSearchRow(
        foldKey: foldKey ?? this.foldKey,
        query: query ?? this.query,
        lastUsed: lastUsed ?? this.lastUsed,
      );
  RecentSearchRow copyWithCompanion(RecentSearchesCompanion data) {
    return RecentSearchRow(
      foldKey: data.foldKey.present ? data.foldKey.value : this.foldKey,
      query: data.query.present ? data.query.value : this.query,
      lastUsed: data.lastUsed.present ? data.lastUsed.value : this.lastUsed,
    );
  }

  @override
  String toString() {
    return (StringBuffer('RecentSearchRow(')
          ..write('foldKey: $foldKey, ')
          ..write('query: $query, ')
          ..write('lastUsed: $lastUsed')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(foldKey, query, lastUsed);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is RecentSearchRow &&
          other.foldKey == this.foldKey &&
          other.query == this.query &&
          other.lastUsed == this.lastUsed);
}

class RecentSearchesCompanion extends UpdateCompanion<RecentSearchRow> {
  final Value<String> foldKey;
  final Value<String> query;
  final Value<int> lastUsed;
  final Value<int> rowid;
  const RecentSearchesCompanion({
    this.foldKey = const Value.absent(),
    this.query = const Value.absent(),
    this.lastUsed = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  RecentSearchesCompanion.insert({
    required String foldKey,
    required String query,
    required int lastUsed,
    this.rowid = const Value.absent(),
  }) : foldKey = Value(foldKey),
       query = Value(query),
       lastUsed = Value(lastUsed);
  static Insertable<RecentSearchRow> custom({
    Expression<String>? foldKey,
    Expression<String>? query,
    Expression<int>? lastUsed,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (foldKey != null) 'fold_key': foldKey,
      if (query != null) 'query': query,
      if (lastUsed != null) 'last_used': lastUsed,
      if (rowid != null) 'rowid': rowid,
    });
  }

  RecentSearchesCompanion copyWith({
    Value<String>? foldKey,
    Value<String>? query,
    Value<int>? lastUsed,
    Value<int>? rowid,
  }) {
    return RecentSearchesCompanion(
      foldKey: foldKey ?? this.foldKey,
      query: query ?? this.query,
      lastUsed: lastUsed ?? this.lastUsed,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (foldKey.present) {
      map['fold_key'] = Variable<String>(foldKey.value);
    }
    if (query.present) {
      map['query'] = Variable<String>(query.value);
    }
    if (lastUsed.present) {
      map['last_used'] = Variable<int>(lastUsed.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('RecentSearchesCompanion(')
          ..write('foldKey: $foldKey, ')
          ..write('query: $query, ')
          ..write('lastUsed: $lastUsed, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DownloadsTable extends Downloads
    with TableInfo<$DownloadsTable, DownloadRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DownloadsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _idMeta = const VerificationMeta('id');
  @override
  late final GeneratedColumn<String> id = GeneratedColumn<String>(
    'id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DownloadKind, String> kind =
      GeneratedColumn<String>(
        'kind',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DownloadKind>($DownloadsTable.$converterkind);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  static const VerificationMeta _targetBookIdMeta = const VerificationMeta(
    'targetBookId',
  );
  @override
  late final GeneratedColumn<String> targetBookId = GeneratedColumn<String>(
    'target_book_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _itemIdMeta = const VerificationMeta('itemId');
  @override
  late final GeneratedColumn<String> itemId = GeneratedColumn<String>(
    'item_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _titleMeta = const VerificationMeta('title');
  @override
  late final GeneratedColumn<String> title = GeneratedColumn<String>(
    'title',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _authorMeta = const VerificationMeta('author');
  @override
  late final GeneratedColumn<String> author = GeneratedColumn<String>(
    'author',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DownloadEntryState, String>
  state = GeneratedColumn<String>(
    'state',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  ).withConverter<DownloadEntryState>($DownloadsTable.$converterstate);
  static const VerificationMeta _stateReasonMeta = const VerificationMeta(
    'stateReason',
  );
  @override
  late final GeneratedColumn<String> stateReason = GeneratedColumn<String>(
    'state_reason',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _attentionFixMeta = const VerificationMeta(
    'attentionFix',
  );
  @override
  late final GeneratedColumn<String> attentionFix = GeneratedColumn<String>(
    'attention_fix',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _queueOrderMeta = const VerificationMeta(
    'queueOrder',
  );
  @override
  late final GeneratedColumn<int> queueOrder = GeneratedColumn<int>(
    'queue_order',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _cellularOnceMeta = const VerificationMeta(
    'cellularOnce',
  );
  @override
  late final GeneratedColumn<bool> cellularOnce = GeneratedColumn<bool>(
    'cellular_once',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("cellular_once" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _encryptionSchemeMeta = const VerificationMeta(
    'encryptionScheme',
  );
  @override
  late final GeneratedColumn<String> encryptionScheme = GeneratedColumn<String>(
    'encryption_scheme',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _metadataJsonMeta = const VerificationMeta(
    'metadataJson',
  );
  @override
  late final GeneratedColumn<String> metadataJson = GeneratedColumn<String>(
    'metadata_json',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _enqueuedAtMeta = const VerificationMeta(
    'enqueuedAt',
  );
  @override
  late final GeneratedColumn<int> enqueuedAt = GeneratedColumn<int>(
    'enqueued_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _finishedAtMeta = const VerificationMeta(
    'finishedAt',
  );
  @override
  late final GeneratedColumn<int> finishedAt = GeneratedColumn<int>(
    'finished_at',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    id,
    kind,
    bookId,
    targetBookId,
    pluginId,
    itemId,
    title,
    author,
    state,
    stateReason,
    attentionFix,
    queueOrder,
    cellularOnce,
    encryptionScheme,
    metadataJson,
    enqueuedAt,
    updatedAt,
    finishedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'downloads';
  @override
  VerificationContext validateIntegrity(
    Insertable<DownloadRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('id')) {
      context.handle(_idMeta, id.isAcceptableOrUnknown(data['id']!, _idMeta));
    } else if (isInserting) {
      context.missing(_idMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('target_book_id')) {
      context.handle(
        _targetBookIdMeta,
        targetBookId.isAcceptableOrUnknown(
          data['target_book_id']!,
          _targetBookIdMeta,
        ),
      );
    }
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    } else if (isInserting) {
      context.missing(_pluginIdMeta);
    }
    if (data.containsKey('item_id')) {
      context.handle(
        _itemIdMeta,
        itemId.isAcceptableOrUnknown(data['item_id']!, _itemIdMeta),
      );
    } else if (isInserting) {
      context.missing(_itemIdMeta);
    }
    if (data.containsKey('title')) {
      context.handle(
        _titleMeta,
        title.isAcceptableOrUnknown(data['title']!, _titleMeta),
      );
    } else if (isInserting) {
      context.missing(_titleMeta);
    }
    if (data.containsKey('author')) {
      context.handle(
        _authorMeta,
        author.isAcceptableOrUnknown(data['author']!, _authorMeta),
      );
    }
    if (data.containsKey('state_reason')) {
      context.handle(
        _stateReasonMeta,
        stateReason.isAcceptableOrUnknown(
          data['state_reason']!,
          _stateReasonMeta,
        ),
      );
    }
    if (data.containsKey('attention_fix')) {
      context.handle(
        _attentionFixMeta,
        attentionFix.isAcceptableOrUnknown(
          data['attention_fix']!,
          _attentionFixMeta,
        ),
      );
    }
    if (data.containsKey('queue_order')) {
      context.handle(
        _queueOrderMeta,
        queueOrder.isAcceptableOrUnknown(data['queue_order']!, _queueOrderMeta),
      );
    } else if (isInserting) {
      context.missing(_queueOrderMeta);
    }
    if (data.containsKey('cellular_once')) {
      context.handle(
        _cellularOnceMeta,
        cellularOnce.isAcceptableOrUnknown(
          data['cellular_once']!,
          _cellularOnceMeta,
        ),
      );
    }
    if (data.containsKey('encryption_scheme')) {
      context.handle(
        _encryptionSchemeMeta,
        encryptionScheme.isAcceptableOrUnknown(
          data['encryption_scheme']!,
          _encryptionSchemeMeta,
        ),
      );
    }
    if (data.containsKey('metadata_json')) {
      context.handle(
        _metadataJsonMeta,
        metadataJson.isAcceptableOrUnknown(
          data['metadata_json']!,
          _metadataJsonMeta,
        ),
      );
    }
    if (data.containsKey('enqueued_at')) {
      context.handle(
        _enqueuedAtMeta,
        enqueuedAt.isAcceptableOrUnknown(data['enqueued_at']!, _enqueuedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_enqueuedAtMeta);
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    if (data.containsKey('finished_at')) {
      context.handle(
        _finishedAtMeta,
        finishedAt.isAcceptableOrUnknown(data['finished_at']!, _finishedAtMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {id};
  @override
  DownloadRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DownloadRow(
      id: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}id'],
      )!,
      kind: $DownloadsTable.$converterkind.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}kind'],
        )!,
      ),
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      targetBookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}target_book_id'],
      ),
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      )!,
      itemId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}item_id'],
      )!,
      title: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}title'],
      )!,
      author: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}author'],
      ),
      state: $DownloadsTable.$converterstate.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}state'],
        )!,
      ),
      stateReason: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}state_reason'],
      ),
      attentionFix: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}attention_fix'],
      ),
      queueOrder: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}queue_order'],
      )!,
      cellularOnce: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}cellular_once'],
      )!,
      encryptionScheme: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}encryption_scheme'],
      ),
      metadataJson: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}metadata_json'],
      ),
      enqueuedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}enqueued_at'],
      )!,
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
      finishedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}finished_at'],
      ),
    );
  }

  @override
  $DownloadsTable createAlias(String alias) {
    return $DownloadsTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<DownloadKind, String, String> $converterkind =
      const EnumNameConverter<DownloadKind>(DownloadKind.values);
  static JsonTypeConverter2<DownloadEntryState, String, String>
  $converterstate = const EnumNameConverter<DownloadEntryState>(
    DownloadEntryState.values,
  );
}

class DownloadRow extends DataClass implements Insertable<DownloadRow> {
  /// Entry id (UUID); names the entry's part-file directory.
  final String id;

  /// `audiobook` or `text`.
  final DownloadKind kind;

  /// The book id assigned at enqueue; the library keeps it at hand-off so
  /// positions and bookmarks made while downloading survive. Unique.
  final String bookId;

  /// The existing book a `text` entry is for; null for an `audiobook`.
  final String? targetBookId;

  /// The plugin that supplied the title. Plain text: not a reference.
  final String pluginId;

  /// The title's id at the plugin.
  final String itemId;

  /// Display title when enqueued.
  final String title;

  /// Display author when enqueued.
  final String? author;

  /// The entry state.
  final DownloadEntryState state;

  /// Why the entry is waiting or needs attention (a stable code).
  final String? stateReason;

  /// The fix offered for `needsAttention` (a stable code, for example
  /// `sign-in`).
  final String? attentionFix;

  /// Position in the queue: first in, first out; one above the highest live
  /// entry at enqueue.
  final int queueOrder;

  /// One-time "Download now on cellular" for this entry.
  final bool cellularOnce;

  /// The descriptor's content-key scheme name; the key itself is in secure
  /// storage. Null when the files are not encrypted.
  final String? encryptionScheme;

  /// JSON the hand-off needs after a restart (chapters, metadata); never a
  /// URL, header or key.
  final String? metadataJson;

  /// When the entry was enqueued, epoch milliseconds (UTC).
  final int enqueuedAt;

  /// When the entry last changed, epoch milliseconds (UTC).
  final int updatedAt;

  /// When the entry was handed off; null before.
  final int? finishedAt;
  const DownloadRow({
    required this.id,
    required this.kind,
    required this.bookId,
    this.targetBookId,
    required this.pluginId,
    required this.itemId,
    required this.title,
    this.author,
    required this.state,
    this.stateReason,
    this.attentionFix,
    required this.queueOrder,
    required this.cellularOnce,
    this.encryptionScheme,
    this.metadataJson,
    required this.enqueuedAt,
    required this.updatedAt,
    this.finishedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['id'] = Variable<String>(id);
    {
      map['kind'] = Variable<String>(
        $DownloadsTable.$converterkind.toSql(kind),
      );
    }
    map['book_id'] = Variable<String>(bookId);
    if (!nullToAbsent || targetBookId != null) {
      map['target_book_id'] = Variable<String>(targetBookId);
    }
    map['plugin_id'] = Variable<String>(pluginId);
    map['item_id'] = Variable<String>(itemId);
    map['title'] = Variable<String>(title);
    if (!nullToAbsent || author != null) {
      map['author'] = Variable<String>(author);
    }
    {
      map['state'] = Variable<String>(
        $DownloadsTable.$converterstate.toSql(state),
      );
    }
    if (!nullToAbsent || stateReason != null) {
      map['state_reason'] = Variable<String>(stateReason);
    }
    if (!nullToAbsent || attentionFix != null) {
      map['attention_fix'] = Variable<String>(attentionFix);
    }
    map['queue_order'] = Variable<int>(queueOrder);
    map['cellular_once'] = Variable<bool>(cellularOnce);
    if (!nullToAbsent || encryptionScheme != null) {
      map['encryption_scheme'] = Variable<String>(encryptionScheme);
    }
    if (!nullToAbsent || metadataJson != null) {
      map['metadata_json'] = Variable<String>(metadataJson);
    }
    map['enqueued_at'] = Variable<int>(enqueuedAt);
    map['updated_at'] = Variable<int>(updatedAt);
    if (!nullToAbsent || finishedAt != null) {
      map['finished_at'] = Variable<int>(finishedAt);
    }
    return map;
  }

  DownloadsCompanion toCompanion(bool nullToAbsent) {
    return DownloadsCompanion(
      id: Value(id),
      kind: Value(kind),
      bookId: Value(bookId),
      targetBookId: targetBookId == null && nullToAbsent
          ? const Value.absent()
          : Value(targetBookId),
      pluginId: Value(pluginId),
      itemId: Value(itemId),
      title: Value(title),
      author: author == null && nullToAbsent
          ? const Value.absent()
          : Value(author),
      state: Value(state),
      stateReason: stateReason == null && nullToAbsent
          ? const Value.absent()
          : Value(stateReason),
      attentionFix: attentionFix == null && nullToAbsent
          ? const Value.absent()
          : Value(attentionFix),
      queueOrder: Value(queueOrder),
      cellularOnce: Value(cellularOnce),
      encryptionScheme: encryptionScheme == null && nullToAbsent
          ? const Value.absent()
          : Value(encryptionScheme),
      metadataJson: metadataJson == null && nullToAbsent
          ? const Value.absent()
          : Value(metadataJson),
      enqueuedAt: Value(enqueuedAt),
      updatedAt: Value(updatedAt),
      finishedAt: finishedAt == null && nullToAbsent
          ? const Value.absent()
          : Value(finishedAt),
    );
  }

  factory DownloadRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DownloadRow(
      id: serializer.fromJson<String>(json['id']),
      kind: $DownloadsTable.$converterkind.fromJson(
        serializer.fromJson<String>(json['kind']),
      ),
      bookId: serializer.fromJson<String>(json['bookId']),
      targetBookId: serializer.fromJson<String?>(json['targetBookId']),
      pluginId: serializer.fromJson<String>(json['pluginId']),
      itemId: serializer.fromJson<String>(json['itemId']),
      title: serializer.fromJson<String>(json['title']),
      author: serializer.fromJson<String?>(json['author']),
      state: $DownloadsTable.$converterstate.fromJson(
        serializer.fromJson<String>(json['state']),
      ),
      stateReason: serializer.fromJson<String?>(json['stateReason']),
      attentionFix: serializer.fromJson<String?>(json['attentionFix']),
      queueOrder: serializer.fromJson<int>(json['queueOrder']),
      cellularOnce: serializer.fromJson<bool>(json['cellularOnce']),
      encryptionScheme: serializer.fromJson<String?>(json['encryptionScheme']),
      metadataJson: serializer.fromJson<String?>(json['metadataJson']),
      enqueuedAt: serializer.fromJson<int>(json['enqueuedAt']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
      finishedAt: serializer.fromJson<int?>(json['finishedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'id': serializer.toJson<String>(id),
      'kind': serializer.toJson<String>(
        $DownloadsTable.$converterkind.toJson(kind),
      ),
      'bookId': serializer.toJson<String>(bookId),
      'targetBookId': serializer.toJson<String?>(targetBookId),
      'pluginId': serializer.toJson<String>(pluginId),
      'itemId': serializer.toJson<String>(itemId),
      'title': serializer.toJson<String>(title),
      'author': serializer.toJson<String?>(author),
      'state': serializer.toJson<String>(
        $DownloadsTable.$converterstate.toJson(state),
      ),
      'stateReason': serializer.toJson<String?>(stateReason),
      'attentionFix': serializer.toJson<String?>(attentionFix),
      'queueOrder': serializer.toJson<int>(queueOrder),
      'cellularOnce': serializer.toJson<bool>(cellularOnce),
      'encryptionScheme': serializer.toJson<String?>(encryptionScheme),
      'metadataJson': serializer.toJson<String?>(metadataJson),
      'enqueuedAt': serializer.toJson<int>(enqueuedAt),
      'updatedAt': serializer.toJson<int>(updatedAt),
      'finishedAt': serializer.toJson<int?>(finishedAt),
    };
  }

  DownloadRow copyWith({
    String? id,
    DownloadKind? kind,
    String? bookId,
    Value<String?> targetBookId = const Value.absent(),
    String? pluginId,
    String? itemId,
    String? title,
    Value<String?> author = const Value.absent(),
    DownloadEntryState? state,
    Value<String?> stateReason = const Value.absent(),
    Value<String?> attentionFix = const Value.absent(),
    int? queueOrder,
    bool? cellularOnce,
    Value<String?> encryptionScheme = const Value.absent(),
    Value<String?> metadataJson = const Value.absent(),
    int? enqueuedAt,
    int? updatedAt,
    Value<int?> finishedAt = const Value.absent(),
  }) => DownloadRow(
    id: id ?? this.id,
    kind: kind ?? this.kind,
    bookId: bookId ?? this.bookId,
    targetBookId: targetBookId.present ? targetBookId.value : this.targetBookId,
    pluginId: pluginId ?? this.pluginId,
    itemId: itemId ?? this.itemId,
    title: title ?? this.title,
    author: author.present ? author.value : this.author,
    state: state ?? this.state,
    stateReason: stateReason.present ? stateReason.value : this.stateReason,
    attentionFix: attentionFix.present ? attentionFix.value : this.attentionFix,
    queueOrder: queueOrder ?? this.queueOrder,
    cellularOnce: cellularOnce ?? this.cellularOnce,
    encryptionScheme: encryptionScheme.present
        ? encryptionScheme.value
        : this.encryptionScheme,
    metadataJson: metadataJson.present ? metadataJson.value : this.metadataJson,
    enqueuedAt: enqueuedAt ?? this.enqueuedAt,
    updatedAt: updatedAt ?? this.updatedAt,
    finishedAt: finishedAt.present ? finishedAt.value : this.finishedAt,
  );
  DownloadRow copyWithCompanion(DownloadsCompanion data) {
    return DownloadRow(
      id: data.id.present ? data.id.value : this.id,
      kind: data.kind.present ? data.kind.value : this.kind,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      targetBookId: data.targetBookId.present
          ? data.targetBookId.value
          : this.targetBookId,
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
      itemId: data.itemId.present ? data.itemId.value : this.itemId,
      title: data.title.present ? data.title.value : this.title,
      author: data.author.present ? data.author.value : this.author,
      state: data.state.present ? data.state.value : this.state,
      stateReason: data.stateReason.present
          ? data.stateReason.value
          : this.stateReason,
      attentionFix: data.attentionFix.present
          ? data.attentionFix.value
          : this.attentionFix,
      queueOrder: data.queueOrder.present
          ? data.queueOrder.value
          : this.queueOrder,
      cellularOnce: data.cellularOnce.present
          ? data.cellularOnce.value
          : this.cellularOnce,
      encryptionScheme: data.encryptionScheme.present
          ? data.encryptionScheme.value
          : this.encryptionScheme,
      metadataJson: data.metadataJson.present
          ? data.metadataJson.value
          : this.metadataJson,
      enqueuedAt: data.enqueuedAt.present
          ? data.enqueuedAt.value
          : this.enqueuedAt,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
      finishedAt: data.finishedAt.present
          ? data.finishedAt.value
          : this.finishedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DownloadRow(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('bookId: $bookId, ')
          ..write('targetBookId: $targetBookId, ')
          ..write('pluginId: $pluginId, ')
          ..write('itemId: $itemId, ')
          ..write('title: $title, ')
          ..write('author: $author, ')
          ..write('state: $state, ')
          ..write('stateReason: $stateReason, ')
          ..write('attentionFix: $attentionFix, ')
          ..write('queueOrder: $queueOrder, ')
          ..write('cellularOnce: $cellularOnce, ')
          ..write('encryptionScheme: $encryptionScheme, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('enqueuedAt: $enqueuedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('finishedAt: $finishedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    id,
    kind,
    bookId,
    targetBookId,
    pluginId,
    itemId,
    title,
    author,
    state,
    stateReason,
    attentionFix,
    queueOrder,
    cellularOnce,
    encryptionScheme,
    metadataJson,
    enqueuedAt,
    updatedAt,
    finishedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DownloadRow &&
          other.id == this.id &&
          other.kind == this.kind &&
          other.bookId == this.bookId &&
          other.targetBookId == this.targetBookId &&
          other.pluginId == this.pluginId &&
          other.itemId == this.itemId &&
          other.title == this.title &&
          other.author == this.author &&
          other.state == this.state &&
          other.stateReason == this.stateReason &&
          other.attentionFix == this.attentionFix &&
          other.queueOrder == this.queueOrder &&
          other.cellularOnce == this.cellularOnce &&
          other.encryptionScheme == this.encryptionScheme &&
          other.metadataJson == this.metadataJson &&
          other.enqueuedAt == this.enqueuedAt &&
          other.updatedAt == this.updatedAt &&
          other.finishedAt == this.finishedAt);
}

class DownloadsCompanion extends UpdateCompanion<DownloadRow> {
  final Value<String> id;
  final Value<DownloadKind> kind;
  final Value<String> bookId;
  final Value<String?> targetBookId;
  final Value<String> pluginId;
  final Value<String> itemId;
  final Value<String> title;
  final Value<String?> author;
  final Value<DownloadEntryState> state;
  final Value<String?> stateReason;
  final Value<String?> attentionFix;
  final Value<int> queueOrder;
  final Value<bool> cellularOnce;
  final Value<String?> encryptionScheme;
  final Value<String?> metadataJson;
  final Value<int> enqueuedAt;
  final Value<int> updatedAt;
  final Value<int?> finishedAt;
  final Value<int> rowid;
  const DownloadsCompanion({
    this.id = const Value.absent(),
    this.kind = const Value.absent(),
    this.bookId = const Value.absent(),
    this.targetBookId = const Value.absent(),
    this.pluginId = const Value.absent(),
    this.itemId = const Value.absent(),
    this.title = const Value.absent(),
    this.author = const Value.absent(),
    this.state = const Value.absent(),
    this.stateReason = const Value.absent(),
    this.attentionFix = const Value.absent(),
    this.queueOrder = const Value.absent(),
    this.cellularOnce = const Value.absent(),
    this.encryptionScheme = const Value.absent(),
    this.metadataJson = const Value.absent(),
    this.enqueuedAt = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.finishedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DownloadsCompanion.insert({
    required String id,
    required DownloadKind kind,
    required String bookId,
    this.targetBookId = const Value.absent(),
    required String pluginId,
    required String itemId,
    required String title,
    this.author = const Value.absent(),
    required DownloadEntryState state,
    this.stateReason = const Value.absent(),
    this.attentionFix = const Value.absent(),
    required int queueOrder,
    this.cellularOnce = const Value.absent(),
    this.encryptionScheme = const Value.absent(),
    this.metadataJson = const Value.absent(),
    required int enqueuedAt,
    required int updatedAt,
    this.finishedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : id = Value(id),
       kind = Value(kind),
       bookId = Value(bookId),
       pluginId = Value(pluginId),
       itemId = Value(itemId),
       title = Value(title),
       state = Value(state),
       queueOrder = Value(queueOrder),
       enqueuedAt = Value(enqueuedAt),
       updatedAt = Value(updatedAt);
  static Insertable<DownloadRow> custom({
    Expression<String>? id,
    Expression<String>? kind,
    Expression<String>? bookId,
    Expression<String>? targetBookId,
    Expression<String>? pluginId,
    Expression<String>? itemId,
    Expression<String>? title,
    Expression<String>? author,
    Expression<String>? state,
    Expression<String>? stateReason,
    Expression<String>? attentionFix,
    Expression<int>? queueOrder,
    Expression<bool>? cellularOnce,
    Expression<String>? encryptionScheme,
    Expression<String>? metadataJson,
    Expression<int>? enqueuedAt,
    Expression<int>? updatedAt,
    Expression<int>? finishedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (id != null) 'id': id,
      if (kind != null) 'kind': kind,
      if (bookId != null) 'book_id': bookId,
      if (targetBookId != null) 'target_book_id': targetBookId,
      if (pluginId != null) 'plugin_id': pluginId,
      if (itemId != null) 'item_id': itemId,
      if (title != null) 'title': title,
      if (author != null) 'author': author,
      if (state != null) 'state': state,
      if (stateReason != null) 'state_reason': stateReason,
      if (attentionFix != null) 'attention_fix': attentionFix,
      if (queueOrder != null) 'queue_order': queueOrder,
      if (cellularOnce != null) 'cellular_once': cellularOnce,
      if (encryptionScheme != null) 'encryption_scheme': encryptionScheme,
      if (metadataJson != null) 'metadata_json': metadataJson,
      if (enqueuedAt != null) 'enqueued_at': enqueuedAt,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (finishedAt != null) 'finished_at': finishedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DownloadsCompanion copyWith({
    Value<String>? id,
    Value<DownloadKind>? kind,
    Value<String>? bookId,
    Value<String?>? targetBookId,
    Value<String>? pluginId,
    Value<String>? itemId,
    Value<String>? title,
    Value<String?>? author,
    Value<DownloadEntryState>? state,
    Value<String?>? stateReason,
    Value<String?>? attentionFix,
    Value<int>? queueOrder,
    Value<bool>? cellularOnce,
    Value<String?>? encryptionScheme,
    Value<String?>? metadataJson,
    Value<int>? enqueuedAt,
    Value<int>? updatedAt,
    Value<int?>? finishedAt,
    Value<int>? rowid,
  }) {
    return DownloadsCompanion(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      bookId: bookId ?? this.bookId,
      targetBookId: targetBookId ?? this.targetBookId,
      pluginId: pluginId ?? this.pluginId,
      itemId: itemId ?? this.itemId,
      title: title ?? this.title,
      author: author ?? this.author,
      state: state ?? this.state,
      stateReason: stateReason ?? this.stateReason,
      attentionFix: attentionFix ?? this.attentionFix,
      queueOrder: queueOrder ?? this.queueOrder,
      cellularOnce: cellularOnce ?? this.cellularOnce,
      encryptionScheme: encryptionScheme ?? this.encryptionScheme,
      metadataJson: metadataJson ?? this.metadataJson,
      enqueuedAt: enqueuedAt ?? this.enqueuedAt,
      updatedAt: updatedAt ?? this.updatedAt,
      finishedAt: finishedAt ?? this.finishedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (id.present) {
      map['id'] = Variable<String>(id.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(
        $DownloadsTable.$converterkind.toSql(kind.value),
      );
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (targetBookId.present) {
      map['target_book_id'] = Variable<String>(targetBookId.value);
    }
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (itemId.present) {
      map['item_id'] = Variable<String>(itemId.value);
    }
    if (title.present) {
      map['title'] = Variable<String>(title.value);
    }
    if (author.present) {
      map['author'] = Variable<String>(author.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(
        $DownloadsTable.$converterstate.toSql(state.value),
      );
    }
    if (stateReason.present) {
      map['state_reason'] = Variable<String>(stateReason.value);
    }
    if (attentionFix.present) {
      map['attention_fix'] = Variable<String>(attentionFix.value);
    }
    if (queueOrder.present) {
      map['queue_order'] = Variable<int>(queueOrder.value);
    }
    if (cellularOnce.present) {
      map['cellular_once'] = Variable<bool>(cellularOnce.value);
    }
    if (encryptionScheme.present) {
      map['encryption_scheme'] = Variable<String>(encryptionScheme.value);
    }
    if (metadataJson.present) {
      map['metadata_json'] = Variable<String>(metadataJson.value);
    }
    if (enqueuedAt.present) {
      map['enqueued_at'] = Variable<int>(enqueuedAt.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (finishedAt.present) {
      map['finished_at'] = Variable<int>(finishedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DownloadsCompanion(')
          ..write('id: $id, ')
          ..write('kind: $kind, ')
          ..write('bookId: $bookId, ')
          ..write('targetBookId: $targetBookId, ')
          ..write('pluginId: $pluginId, ')
          ..write('itemId: $itemId, ')
          ..write('title: $title, ')
          ..write('author: $author, ')
          ..write('state: $state, ')
          ..write('stateReason: $stateReason, ')
          ..write('attentionFix: $attentionFix, ')
          ..write('queueOrder: $queueOrder, ')
          ..write('cellularOnce: $cellularOnce, ')
          ..write('encryptionScheme: $encryptionScheme, ')
          ..write('metadataJson: $metadataJson, ')
          ..write('enqueuedAt: $enqueuedAt, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('finishedAt: $finishedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $DownloadFilesTable extends DownloadFiles
    with TableInfo<$DownloadFilesTable, DownloadFileRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $DownloadFilesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _entryIdMeta = const VerificationMeta(
    'entryId',
  );
  @override
  late final GeneratedColumn<String> entryId = GeneratedColumn<String>(
    'entry_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES downloads (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _ordinalMeta = const VerificationMeta(
    'ordinal',
  );
  @override
  late final GeneratedColumn<int> ordinal = GeneratedColumn<int>(
    'ordinal',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"ordinal" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  late final GeneratedColumnWithTypeConverter<DownloadFileState, String> state =
      GeneratedColumn<String>(
        'state',
        aliasedName,
        false,
        type: DriftSqlType.string,
        requiredDuringInsert: true,
      ).withConverter<DownloadFileState>($DownloadFilesTable.$converterstate);
  static const VerificationMeta _sizeBytesMeta = const VerificationMeta(
    'sizeBytes',
  );
  @override
  late final GeneratedColumn<int> sizeBytes = GeneratedColumn<int>(
    'size_bytes',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"size_bytes" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _sha256Meta = const VerificationMeta('sha256');
  @override
  late final GeneratedColumn<String> sha256 = GeneratedColumn<String>(
    'sha256',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _mimeTypeMeta = const VerificationMeta(
    'mimeType',
  );
  @override
  late final GeneratedColumn<String> mimeType = GeneratedColumn<String>(
    'mime_type',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bytesDoneMeta = const VerificationMeta(
    'bytesDone',
  );
  @override
  late final GeneratedColumn<int> bytesDone = GeneratedColumn<int>(
    'bytes_done',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"bytes_done" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _etagMeta = const VerificationMeta('etag');
  @override
  late final GeneratedColumn<String> etag = GeneratedColumn<String>(
    'etag',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _lastModifiedMeta = const VerificationMeta(
    'lastModified',
  );
  @override
  late final GeneratedColumn<String> lastModified = GeneratedColumn<String>(
    'last_modified',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _attemptsMeta = const VerificationMeta(
    'attempts',
  );
  @override
  late final GeneratedColumn<int> attempts = GeneratedColumn<int>(
    'attempts',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _errorCodeMeta = const VerificationMeta(
    'errorCode',
  );
  @override
  late final GeneratedColumn<String> errorCode = GeneratedColumn<String>(
    'error_code',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _updatedAtMeta = const VerificationMeta(
    'updatedAt',
  );
  @override
  late final GeneratedColumn<int> updatedAt = GeneratedColumn<int>(
    'updated_at',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    entryId,
    ordinal,
    state,
    sizeBytes,
    sha256,
    mimeType,
    bytesDone,
    etag,
    lastModified,
    attempts,
    errorCode,
    updatedAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'download_files';
  @override
  VerificationContext validateIntegrity(
    Insertable<DownloadFileRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('entry_id')) {
      context.handle(
        _entryIdMeta,
        entryId.isAcceptableOrUnknown(data['entry_id']!, _entryIdMeta),
      );
    } else if (isInserting) {
      context.missing(_entryIdMeta);
    }
    if (data.containsKey('ordinal')) {
      context.handle(
        _ordinalMeta,
        ordinal.isAcceptableOrUnknown(data['ordinal']!, _ordinalMeta),
      );
    } else if (isInserting) {
      context.missing(_ordinalMeta);
    }
    if (data.containsKey('size_bytes')) {
      context.handle(
        _sizeBytesMeta,
        sizeBytes.isAcceptableOrUnknown(data['size_bytes']!, _sizeBytesMeta),
      );
    } else if (isInserting) {
      context.missing(_sizeBytesMeta);
    }
    if (data.containsKey('sha256')) {
      context.handle(
        _sha256Meta,
        sha256.isAcceptableOrUnknown(data['sha256']!, _sha256Meta),
      );
    }
    if (data.containsKey('mime_type')) {
      context.handle(
        _mimeTypeMeta,
        mimeType.isAcceptableOrUnknown(data['mime_type']!, _mimeTypeMeta),
      );
    } else if (isInserting) {
      context.missing(_mimeTypeMeta);
    }
    if (data.containsKey('bytes_done')) {
      context.handle(
        _bytesDoneMeta,
        bytesDone.isAcceptableOrUnknown(data['bytes_done']!, _bytesDoneMeta),
      );
    }
    if (data.containsKey('etag')) {
      context.handle(
        _etagMeta,
        etag.isAcceptableOrUnknown(data['etag']!, _etagMeta),
      );
    }
    if (data.containsKey('last_modified')) {
      context.handle(
        _lastModifiedMeta,
        lastModified.isAcceptableOrUnknown(
          data['last_modified']!,
          _lastModifiedMeta,
        ),
      );
    }
    if (data.containsKey('attempts')) {
      context.handle(
        _attemptsMeta,
        attempts.isAcceptableOrUnknown(data['attempts']!, _attemptsMeta),
      );
    }
    if (data.containsKey('error_code')) {
      context.handle(
        _errorCodeMeta,
        errorCode.isAcceptableOrUnknown(data['error_code']!, _errorCodeMeta),
      );
    }
    if (data.containsKey('updated_at')) {
      context.handle(
        _updatedAtMeta,
        updatedAt.isAcceptableOrUnknown(data['updated_at']!, _updatedAtMeta),
      );
    } else if (isInserting) {
      context.missing(_updatedAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {entryId, ordinal};
  @override
  DownloadFileRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return DownloadFileRow(
      entryId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}entry_id'],
      )!,
      ordinal: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}ordinal'],
      )!,
      state: $DownloadFilesTable.$converterstate.fromSql(
        attachedDatabase.typeMapping.read(
          DriftSqlType.string,
          data['${effectivePrefix}state'],
        )!,
      ),
      sizeBytes: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}size_bytes'],
      )!,
      sha256: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}sha256'],
      ),
      mimeType: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}mime_type'],
      )!,
      bytesDone: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}bytes_done'],
      )!,
      etag: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}etag'],
      ),
      lastModified: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}last_modified'],
      ),
      attempts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}attempts'],
      )!,
      errorCode: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}error_code'],
      ),
      updatedAt: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}updated_at'],
      )!,
    );
  }

  @override
  $DownloadFilesTable createAlias(String alias) {
    return $DownloadFilesTable(attachedDatabase, alias);
  }

  static JsonTypeConverter2<DownloadFileState, String, String> $converterstate =
      const EnumNameConverter<DownloadFileState>(DownloadFileState.values);
}

class DownloadFileRow extends DataClass implements Insertable<DownloadFileRow> {
  /// The owning entry.
  final String entryId;

  /// Position among the entry's files, from 0 (play and hand-off order).
  final int ordinal;

  /// The file state.
  final DownloadFileState state;

  /// Expected size of the transferred bytes (ciphertext when encrypted).
  final int sizeBytes;

  /// Expected SHA-256 of the transferred bytes, lower-case hex; null when the
  /// descriptor has none.
  final String? sha256;

  /// The descriptor's MIME type.
  final String mimeType;

  /// Bytes written to the part file at the last flush. Advisory: the part
  /// file's length on disk is the truth (design D9).
  final int bytesDone;

  /// `ETag` of the last response, sent back as `If-Range`.
  final String? etag;

  /// `Last-Modified` of the last response, the `If-Range` fallback.
  final String? lastModified;

  /// Transfer or verification attempts so far.
  final int attempts;

  /// Stable code of the last failure, without secrets.
  final String? errorCode;

  /// When the file last changed, epoch milliseconds (UTC).
  final int updatedAt;
  const DownloadFileRow({
    required this.entryId,
    required this.ordinal,
    required this.state,
    required this.sizeBytes,
    this.sha256,
    required this.mimeType,
    required this.bytesDone,
    this.etag,
    this.lastModified,
    required this.attempts,
    this.errorCode,
    required this.updatedAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['entry_id'] = Variable<String>(entryId);
    map['ordinal'] = Variable<int>(ordinal);
    {
      map['state'] = Variable<String>(
        $DownloadFilesTable.$converterstate.toSql(state),
      );
    }
    map['size_bytes'] = Variable<int>(sizeBytes);
    if (!nullToAbsent || sha256 != null) {
      map['sha256'] = Variable<String>(sha256);
    }
    map['mime_type'] = Variable<String>(mimeType);
    map['bytes_done'] = Variable<int>(bytesDone);
    if (!nullToAbsent || etag != null) {
      map['etag'] = Variable<String>(etag);
    }
    if (!nullToAbsent || lastModified != null) {
      map['last_modified'] = Variable<String>(lastModified);
    }
    map['attempts'] = Variable<int>(attempts);
    if (!nullToAbsent || errorCode != null) {
      map['error_code'] = Variable<String>(errorCode);
    }
    map['updated_at'] = Variable<int>(updatedAt);
    return map;
  }

  DownloadFilesCompanion toCompanion(bool nullToAbsent) {
    return DownloadFilesCompanion(
      entryId: Value(entryId),
      ordinal: Value(ordinal),
      state: Value(state),
      sizeBytes: Value(sizeBytes),
      sha256: sha256 == null && nullToAbsent
          ? const Value.absent()
          : Value(sha256),
      mimeType: Value(mimeType),
      bytesDone: Value(bytesDone),
      etag: etag == null && nullToAbsent ? const Value.absent() : Value(etag),
      lastModified: lastModified == null && nullToAbsent
          ? const Value.absent()
          : Value(lastModified),
      attempts: Value(attempts),
      errorCode: errorCode == null && nullToAbsent
          ? const Value.absent()
          : Value(errorCode),
      updatedAt: Value(updatedAt),
    );
  }

  factory DownloadFileRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return DownloadFileRow(
      entryId: serializer.fromJson<String>(json['entryId']),
      ordinal: serializer.fromJson<int>(json['ordinal']),
      state: $DownloadFilesTable.$converterstate.fromJson(
        serializer.fromJson<String>(json['state']),
      ),
      sizeBytes: serializer.fromJson<int>(json['sizeBytes']),
      sha256: serializer.fromJson<String?>(json['sha256']),
      mimeType: serializer.fromJson<String>(json['mimeType']),
      bytesDone: serializer.fromJson<int>(json['bytesDone']),
      etag: serializer.fromJson<String?>(json['etag']),
      lastModified: serializer.fromJson<String?>(json['lastModified']),
      attempts: serializer.fromJson<int>(json['attempts']),
      errorCode: serializer.fromJson<String?>(json['errorCode']),
      updatedAt: serializer.fromJson<int>(json['updatedAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'entryId': serializer.toJson<String>(entryId),
      'ordinal': serializer.toJson<int>(ordinal),
      'state': serializer.toJson<String>(
        $DownloadFilesTable.$converterstate.toJson(state),
      ),
      'sizeBytes': serializer.toJson<int>(sizeBytes),
      'sha256': serializer.toJson<String?>(sha256),
      'mimeType': serializer.toJson<String>(mimeType),
      'bytesDone': serializer.toJson<int>(bytesDone),
      'etag': serializer.toJson<String?>(etag),
      'lastModified': serializer.toJson<String?>(lastModified),
      'attempts': serializer.toJson<int>(attempts),
      'errorCode': serializer.toJson<String?>(errorCode),
      'updatedAt': serializer.toJson<int>(updatedAt),
    };
  }

  DownloadFileRow copyWith({
    String? entryId,
    int? ordinal,
    DownloadFileState? state,
    int? sizeBytes,
    Value<String?> sha256 = const Value.absent(),
    String? mimeType,
    int? bytesDone,
    Value<String?> etag = const Value.absent(),
    Value<String?> lastModified = const Value.absent(),
    int? attempts,
    Value<String?> errorCode = const Value.absent(),
    int? updatedAt,
  }) => DownloadFileRow(
    entryId: entryId ?? this.entryId,
    ordinal: ordinal ?? this.ordinal,
    state: state ?? this.state,
    sizeBytes: sizeBytes ?? this.sizeBytes,
    sha256: sha256.present ? sha256.value : this.sha256,
    mimeType: mimeType ?? this.mimeType,
    bytesDone: bytesDone ?? this.bytesDone,
    etag: etag.present ? etag.value : this.etag,
    lastModified: lastModified.present ? lastModified.value : this.lastModified,
    attempts: attempts ?? this.attempts,
    errorCode: errorCode.present ? errorCode.value : this.errorCode,
    updatedAt: updatedAt ?? this.updatedAt,
  );
  DownloadFileRow copyWithCompanion(DownloadFilesCompanion data) {
    return DownloadFileRow(
      entryId: data.entryId.present ? data.entryId.value : this.entryId,
      ordinal: data.ordinal.present ? data.ordinal.value : this.ordinal,
      state: data.state.present ? data.state.value : this.state,
      sizeBytes: data.sizeBytes.present ? data.sizeBytes.value : this.sizeBytes,
      sha256: data.sha256.present ? data.sha256.value : this.sha256,
      mimeType: data.mimeType.present ? data.mimeType.value : this.mimeType,
      bytesDone: data.bytesDone.present ? data.bytesDone.value : this.bytesDone,
      etag: data.etag.present ? data.etag.value : this.etag,
      lastModified: data.lastModified.present
          ? data.lastModified.value
          : this.lastModified,
      attempts: data.attempts.present ? data.attempts.value : this.attempts,
      errorCode: data.errorCode.present ? data.errorCode.value : this.errorCode,
      updatedAt: data.updatedAt.present ? data.updatedAt.value : this.updatedAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('DownloadFileRow(')
          ..write('entryId: $entryId, ')
          ..write('ordinal: $ordinal, ')
          ..write('state: $state, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('bytesDone: $bytesDone, ')
          ..write('etag: $etag, ')
          ..write('lastModified: $lastModified, ')
          ..write('attempts: $attempts, ')
          ..write('errorCode: $errorCode, ')
          ..write('updatedAt: $updatedAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    entryId,
    ordinal,
    state,
    sizeBytes,
    sha256,
    mimeType,
    bytesDone,
    etag,
    lastModified,
    attempts,
    errorCode,
    updatedAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is DownloadFileRow &&
          other.entryId == this.entryId &&
          other.ordinal == this.ordinal &&
          other.state == this.state &&
          other.sizeBytes == this.sizeBytes &&
          other.sha256 == this.sha256 &&
          other.mimeType == this.mimeType &&
          other.bytesDone == this.bytesDone &&
          other.etag == this.etag &&
          other.lastModified == this.lastModified &&
          other.attempts == this.attempts &&
          other.errorCode == this.errorCode &&
          other.updatedAt == this.updatedAt);
}

class DownloadFilesCompanion extends UpdateCompanion<DownloadFileRow> {
  final Value<String> entryId;
  final Value<int> ordinal;
  final Value<DownloadFileState> state;
  final Value<int> sizeBytes;
  final Value<String?> sha256;
  final Value<String> mimeType;
  final Value<int> bytesDone;
  final Value<String?> etag;
  final Value<String?> lastModified;
  final Value<int> attempts;
  final Value<String?> errorCode;
  final Value<int> updatedAt;
  final Value<int> rowid;
  const DownloadFilesCompanion({
    this.entryId = const Value.absent(),
    this.ordinal = const Value.absent(),
    this.state = const Value.absent(),
    this.sizeBytes = const Value.absent(),
    this.sha256 = const Value.absent(),
    this.mimeType = const Value.absent(),
    this.bytesDone = const Value.absent(),
    this.etag = const Value.absent(),
    this.lastModified = const Value.absent(),
    this.attempts = const Value.absent(),
    this.errorCode = const Value.absent(),
    this.updatedAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  DownloadFilesCompanion.insert({
    required String entryId,
    required int ordinal,
    required DownloadFileState state,
    required int sizeBytes,
    this.sha256 = const Value.absent(),
    required String mimeType,
    this.bytesDone = const Value.absent(),
    this.etag = const Value.absent(),
    this.lastModified = const Value.absent(),
    this.attempts = const Value.absent(),
    this.errorCode = const Value.absent(),
    required int updatedAt,
    this.rowid = const Value.absent(),
  }) : entryId = Value(entryId),
       ordinal = Value(ordinal),
       state = Value(state),
       sizeBytes = Value(sizeBytes),
       mimeType = Value(mimeType),
       updatedAt = Value(updatedAt);
  static Insertable<DownloadFileRow> custom({
    Expression<String>? entryId,
    Expression<int>? ordinal,
    Expression<String>? state,
    Expression<int>? sizeBytes,
    Expression<String>? sha256,
    Expression<String>? mimeType,
    Expression<int>? bytesDone,
    Expression<String>? etag,
    Expression<String>? lastModified,
    Expression<int>? attempts,
    Expression<String>? errorCode,
    Expression<int>? updatedAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (entryId != null) 'entry_id': entryId,
      if (ordinal != null) 'ordinal': ordinal,
      if (state != null) 'state': state,
      if (sizeBytes != null) 'size_bytes': sizeBytes,
      if (sha256 != null) 'sha256': sha256,
      if (mimeType != null) 'mime_type': mimeType,
      if (bytesDone != null) 'bytes_done': bytesDone,
      if (etag != null) 'etag': etag,
      if (lastModified != null) 'last_modified': lastModified,
      if (attempts != null) 'attempts': attempts,
      if (errorCode != null) 'error_code': errorCode,
      if (updatedAt != null) 'updated_at': updatedAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  DownloadFilesCompanion copyWith({
    Value<String>? entryId,
    Value<int>? ordinal,
    Value<DownloadFileState>? state,
    Value<int>? sizeBytes,
    Value<String?>? sha256,
    Value<String>? mimeType,
    Value<int>? bytesDone,
    Value<String?>? etag,
    Value<String?>? lastModified,
    Value<int>? attempts,
    Value<String?>? errorCode,
    Value<int>? updatedAt,
    Value<int>? rowid,
  }) {
    return DownloadFilesCompanion(
      entryId: entryId ?? this.entryId,
      ordinal: ordinal ?? this.ordinal,
      state: state ?? this.state,
      sizeBytes: sizeBytes ?? this.sizeBytes,
      sha256: sha256 ?? this.sha256,
      mimeType: mimeType ?? this.mimeType,
      bytesDone: bytesDone ?? this.bytesDone,
      etag: etag ?? this.etag,
      lastModified: lastModified ?? this.lastModified,
      attempts: attempts ?? this.attempts,
      errorCode: errorCode ?? this.errorCode,
      updatedAt: updatedAt ?? this.updatedAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (entryId.present) {
      map['entry_id'] = Variable<String>(entryId.value);
    }
    if (ordinal.present) {
      map['ordinal'] = Variable<int>(ordinal.value);
    }
    if (state.present) {
      map['state'] = Variable<String>(
        $DownloadFilesTable.$converterstate.toSql(state.value),
      );
    }
    if (sizeBytes.present) {
      map['size_bytes'] = Variable<int>(sizeBytes.value);
    }
    if (sha256.present) {
      map['sha256'] = Variable<String>(sha256.value);
    }
    if (mimeType.present) {
      map['mime_type'] = Variable<String>(mimeType.value);
    }
    if (bytesDone.present) {
      map['bytes_done'] = Variable<int>(bytesDone.value);
    }
    if (etag.present) {
      map['etag'] = Variable<String>(etag.value);
    }
    if (lastModified.present) {
      map['last_modified'] = Variable<String>(lastModified.value);
    }
    if (attempts.present) {
      map['attempts'] = Variable<int>(attempts.value);
    }
    if (errorCode.present) {
      map['error_code'] = Variable<String>(errorCode.value);
    }
    if (updatedAt.present) {
      map['updated_at'] = Variable<int>(updatedAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('DownloadFilesCompanion(')
          ..write('entryId: $entryId, ')
          ..write('ordinal: $ordinal, ')
          ..write('state: $state, ')
          ..write('sizeBytes: $sizeBytes, ')
          ..write('sha256: $sha256, ')
          ..write('mimeType: $mimeType, ')
          ..write('bytesDone: $bytesDone, ')
          ..write('etag: $etag, ')
          ..write('lastModified: $lastModified, ')
          ..write('attempts: $attempts, ')
          ..write('errorCode: $errorCode, ')
          ..write('updatedAt: $updatedAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PlayQueueEntriesTable extends PlayQueueEntries
    with TableInfo<$PlayQueueEntriesTable, PlayQueueRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlayQueueEntriesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _positionMeta = const VerificationMeta(
    'position',
  );
  @override
  late final GeneratedColumn<int> position = GeneratedColumn<int>(
    'position',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways('UNIQUE'),
  );
  @override
  List<GeneratedColumn> get $columns => [bookId, position];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'play_queue';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlayQueueRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('position')) {
      context.handle(
        _positionMeta,
        position.isAcceptableOrUnknown(data['position']!, _positionMeta),
      );
    } else if (isInserting) {
      context.missing(_positionMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  PlayQueueRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlayQueueRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      position: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}position'],
      )!,
    );
  }

  @override
  $PlayQueueEntriesTable createAlias(String alias) {
    return $PlayQueueEntriesTable(attachedDatabase, alias);
  }
}

class PlayQueueRow extends DataClass implements Insertable<PlayQueueRow> {
  /// The queued book; deleting the book removes the row.
  final String bookId;

  /// The place in the queue, from 0 (the head).
  final int position;
  const PlayQueueRow({required this.bookId, required this.position});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['position'] = Variable<int>(position);
    return map;
  }

  PlayQueueEntriesCompanion toCompanion(bool nullToAbsent) {
    return PlayQueueEntriesCompanion(
      bookId: Value(bookId),
      position: Value(position),
    );
  }

  factory PlayQueueRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlayQueueRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      position: serializer.fromJson<int>(json['position']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'position': serializer.toJson<int>(position),
    };
  }

  PlayQueueRow copyWith({String? bookId, int? position}) => PlayQueueRow(
    bookId: bookId ?? this.bookId,
    position: position ?? this.position,
  );
  PlayQueueRow copyWithCompanion(PlayQueueEntriesCompanion data) {
    return PlayQueueRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      position: data.position.present ? data.position.value : this.position,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlayQueueRow(')
          ..write('bookId: $bookId, ')
          ..write('position: $position')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(bookId, position);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlayQueueRow &&
          other.bookId == this.bookId &&
          other.position == this.position);
}

class PlayQueueEntriesCompanion extends UpdateCompanion<PlayQueueRow> {
  final Value<String> bookId;
  final Value<int> position;
  final Value<int> rowid;
  const PlayQueueEntriesCompanion({
    this.bookId = const Value.absent(),
    this.position = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlayQueueEntriesCompanion.insert({
    required String bookId,
    required int position,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       position = Value(position);
  static Insertable<PlayQueueRow> custom({
    Expression<String>? bookId,
    Expression<int>? position,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (position != null) 'position': position,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlayQueueEntriesCompanion copyWith({
    Value<String>? bookId,
    Value<int>? position,
    Value<int>? rowid,
  }) {
    return PlayQueueEntriesCompanion(
      bookId: bookId ?? this.bookId,
      position: position ?? this.position,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (position.present) {
      map['position'] = Variable<int>(position.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlayQueueEntriesCompanion(')
          ..write('bookId: $bookId, ')
          ..write('position: $position, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BookDetailRowsTable extends BookDetailRows
    with TableInfo<$BookDetailRowsTable, BookDetailRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BookDetailRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _fieldMeta = const VerificationMeta('field');
  @override
  late final GeneratedColumn<String> field = GeneratedColumn<String>(
    'field',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _valueMeta = const VerificationMeta('value');
  @override
  late final GeneratedColumn<String> value = GeneratedColumn<String>(
    'value',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _originMeta = const VerificationMeta('origin');
  @override
  late final GeneratedColumn<String> origin = GeneratedColumn<String>(
    'origin',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>(
      "\"origin\" IN ('user', 'file', 'plugin')",
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _pluginIdMeta = const VerificationMeta(
    'pluginId',
  );
  @override
  late final GeneratedColumn<String> pluginId = GeneratedColumn<String>(
    'plugin_id',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    field,
    value,
    origin,
    pluginId,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'book_details';
  @override
  VerificationContext validateIntegrity(
    Insertable<BookDetailRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('field')) {
      context.handle(
        _fieldMeta,
        field.isAcceptableOrUnknown(data['field']!, _fieldMeta),
      );
    } else if (isInserting) {
      context.missing(_fieldMeta);
    }
    if (data.containsKey('value')) {
      context.handle(
        _valueMeta,
        value.isAcceptableOrUnknown(data['value']!, _valueMeta),
      );
    }
    if (data.containsKey('origin')) {
      context.handle(
        _originMeta,
        origin.isAcceptableOrUnknown(data['origin']!, _originMeta),
      );
    } else if (isInserting) {
      context.missing(_originMeta);
    }
    if (data.containsKey('plugin_id')) {
      context.handle(
        _pluginIdMeta,
        pluginId.isAcceptableOrUnknown(data['plugin_id']!, _pluginIdMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, field};
  @override
  BookDetailRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BookDetailRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      field: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}field'],
      )!,
      value: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}value'],
      ),
      origin: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}origin'],
      )!,
      pluginId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}plugin_id'],
      ),
    );
  }

  @override
  $BookDetailRowsTable createAlias(String alias) {
    return $BookDetailRowsTable(attachedDatabase, alias);
  }
}

class BookDetailRow extends DataClass implements Insertable<BookDetailRow> {
  /// The book.
  final String bookId;

  /// Which detail.
  final String field;

  /// The value: text, or JSON for narrators and series; null when cleared.
  final String? value;

  /// Who the value is from.
  final String origin;

  /// The plugin's id for the origin `plugin`, else null.
  final String? pluginId;
  const BookDetailRow({
    required this.bookId,
    required this.field,
    this.value,
    required this.origin,
    this.pluginId,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['field'] = Variable<String>(field);
    if (!nullToAbsent || value != null) {
      map['value'] = Variable<String>(value);
    }
    map['origin'] = Variable<String>(origin);
    if (!nullToAbsent || pluginId != null) {
      map['plugin_id'] = Variable<String>(pluginId);
    }
    return map;
  }

  BookDetailRowsCompanion toCompanion(bool nullToAbsent) {
    return BookDetailRowsCompanion(
      bookId: Value(bookId),
      field: Value(field),
      value: value == null && nullToAbsent
          ? const Value.absent()
          : Value(value),
      origin: Value(origin),
      pluginId: pluginId == null && nullToAbsent
          ? const Value.absent()
          : Value(pluginId),
    );
  }

  factory BookDetailRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BookDetailRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      field: serializer.fromJson<String>(json['field']),
      value: serializer.fromJson<String?>(json['value']),
      origin: serializer.fromJson<String>(json['origin']),
      pluginId: serializer.fromJson<String?>(json['pluginId']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'field': serializer.toJson<String>(field),
      'value': serializer.toJson<String?>(value),
      'origin': serializer.toJson<String>(origin),
      'pluginId': serializer.toJson<String?>(pluginId),
    };
  }

  BookDetailRow copyWith({
    String? bookId,
    String? field,
    Value<String?> value = const Value.absent(),
    String? origin,
    Value<String?> pluginId = const Value.absent(),
  }) => BookDetailRow(
    bookId: bookId ?? this.bookId,
    field: field ?? this.field,
    value: value.present ? value.value : this.value,
    origin: origin ?? this.origin,
    pluginId: pluginId.present ? pluginId.value : this.pluginId,
  );
  BookDetailRow copyWithCompanion(BookDetailRowsCompanion data) {
    return BookDetailRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      field: data.field.present ? data.field.value : this.field,
      value: data.value.present ? data.value.value : this.value,
      origin: data.origin.present ? data.origin.value : this.origin,
      pluginId: data.pluginId.present ? data.pluginId.value : this.pluginId,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BookDetailRow(')
          ..write('bookId: $bookId, ')
          ..write('field: $field, ')
          ..write('value: $value, ')
          ..write('origin: $origin, ')
          ..write('pluginId: $pluginId')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(bookId, field, value, origin, pluginId);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BookDetailRow &&
          other.bookId == this.bookId &&
          other.field == this.field &&
          other.value == this.value &&
          other.origin == this.origin &&
          other.pluginId == this.pluginId);
}

class BookDetailRowsCompanion extends UpdateCompanion<BookDetailRow> {
  final Value<String> bookId;
  final Value<String> field;
  final Value<String?> value;
  final Value<String> origin;
  final Value<String?> pluginId;
  final Value<int> rowid;
  const BookDetailRowsCompanion({
    this.bookId = const Value.absent(),
    this.field = const Value.absent(),
    this.value = const Value.absent(),
    this.origin = const Value.absent(),
    this.pluginId = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BookDetailRowsCompanion.insert({
    required String bookId,
    required String field,
    this.value = const Value.absent(),
    required String origin,
    this.pluginId = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       field = Value(field),
       origin = Value(origin);
  static Insertable<BookDetailRow> custom({
    Expression<String>? bookId,
    Expression<String>? field,
    Expression<String>? value,
    Expression<String>? origin,
    Expression<String>? pluginId,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (field != null) 'field': field,
      if (value != null) 'value': value,
      if (origin != null) 'origin': origin,
      if (pluginId != null) 'plugin_id': pluginId,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BookDetailRowsCompanion copyWith({
    Value<String>? bookId,
    Value<String>? field,
    Value<String?>? value,
    Value<String>? origin,
    Value<String?>? pluginId,
    Value<int>? rowid,
  }) {
    return BookDetailRowsCompanion(
      bookId: bookId ?? this.bookId,
      field: field ?? this.field,
      value: value ?? this.value,
      origin: origin ?? this.origin,
      pluginId: pluginId ?? this.pluginId,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (field.present) {
      map['field'] = Variable<String>(field.value);
    }
    if (value.present) {
      map['value'] = Variable<String>(value.value);
    }
    if (origin.present) {
      map['origin'] = Variable<String>(origin.value);
    }
    if (pluginId.present) {
      map['plugin_id'] = Variable<String>(pluginId.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BookDetailRowsCompanion(')
          ..write('bookId: $bookId, ')
          ..write('field: $field, ')
          ..write('value: $value, ')
          ..write('origin: $origin, ')
          ..write('pluginId: $pluginId, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $PlayedStretchesTable extends PlayedStretches
    with TableInfo<$PlayedStretchesTable, PlayedStretchRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $PlayedStretchesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _startMsMeta = const VerificationMeta(
    'startMs',
  );
  @override
  late final GeneratedColumn<int> startMs = GeneratedColumn<int>(
    'start_ms',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"start_ms" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _endMsMeta = const VerificationMeta('endMs');
  @override
  late final GeneratedColumn<int> endMs = GeneratedColumn<int>(
    'end_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [bookId, startMs, endMs];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'played_stretches';
  @override
  VerificationContext validateIntegrity(
    Insertable<PlayedStretchRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('start_ms')) {
      context.handle(
        _startMsMeta,
        startMs.isAcceptableOrUnknown(data['start_ms']!, _startMsMeta),
      );
    } else if (isInserting) {
      context.missing(_startMsMeta);
    }
    if (data.containsKey('end_ms')) {
      context.handle(
        _endMsMeta,
        endMs.isAcceptableOrUnknown(data['end_ms']!, _endMsMeta),
      );
    } else if (isInserting) {
      context.missing(_endMsMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, startMs};
  @override
  PlayedStretchRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return PlayedStretchRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      startMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}start_ms'],
      )!,
      endMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}end_ms'],
      )!,
    );
  }

  @override
  $PlayedStretchesTable createAlias(String alias) {
    return $PlayedStretchesTable(attachedDatabase, alias);
  }
}

class PlayedStretchRow extends DataClass
    implements Insertable<PlayedStretchRow> {
  /// The book.
  final String bookId;

  /// Where playing began.
  final int startMs;

  /// Where it stopped.
  final int endMs;
  const PlayedStretchRow({
    required this.bookId,
    required this.startMs,
    required this.endMs,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['start_ms'] = Variable<int>(startMs);
    map['end_ms'] = Variable<int>(endMs);
    return map;
  }

  PlayedStretchesCompanion toCompanion(bool nullToAbsent) {
    return PlayedStretchesCompanion(
      bookId: Value(bookId),
      startMs: Value(startMs),
      endMs: Value(endMs),
    );
  }

  factory PlayedStretchRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return PlayedStretchRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      startMs: serializer.fromJson<int>(json['startMs']),
      endMs: serializer.fromJson<int>(json['endMs']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'startMs': serializer.toJson<int>(startMs),
      'endMs': serializer.toJson<int>(endMs),
    };
  }

  PlayedStretchRow copyWith({String? bookId, int? startMs, int? endMs}) =>
      PlayedStretchRow(
        bookId: bookId ?? this.bookId,
        startMs: startMs ?? this.startMs,
        endMs: endMs ?? this.endMs,
      );
  PlayedStretchRow copyWithCompanion(PlayedStretchesCompanion data) {
    return PlayedStretchRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      startMs: data.startMs.present ? data.startMs.value : this.startMs,
      endMs: data.endMs.present ? data.endMs.value : this.endMs,
    );
  }

  @override
  String toString() {
    return (StringBuffer('PlayedStretchRow(')
          ..write('bookId: $bookId, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(bookId, startMs, endMs);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is PlayedStretchRow &&
          other.bookId == this.bookId &&
          other.startMs == this.startMs &&
          other.endMs == this.endMs);
}

class PlayedStretchesCompanion extends UpdateCompanion<PlayedStretchRow> {
  final Value<String> bookId;
  final Value<int> startMs;
  final Value<int> endMs;
  final Value<int> rowid;
  const PlayedStretchesCompanion({
    this.bookId = const Value.absent(),
    this.startMs = const Value.absent(),
    this.endMs = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  PlayedStretchesCompanion.insert({
    required String bookId,
    required int startMs,
    required int endMs,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       startMs = Value(startMs),
       endMs = Value(endMs);
  static Insertable<PlayedStretchRow> custom({
    Expression<String>? bookId,
    Expression<int>? startMs,
    Expression<int>? endMs,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (startMs != null) 'start_ms': startMs,
      if (endMs != null) 'end_ms': endMs,
      if (rowid != null) 'rowid': rowid,
    });
  }

  PlayedStretchesCompanion copyWith({
    Value<String>? bookId,
    Value<int>? startMs,
    Value<int>? endMs,
    Value<int>? rowid,
  }) {
    return PlayedStretchesCompanion(
      bookId: bookId ?? this.bookId,
      startMs: startMs ?? this.startMs,
      endMs: endMs ?? this.endMs,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (startMs.present) {
      map['start_ms'] = Variable<int>(startMs.value);
    }
    if (endMs.present) {
      map['end_ms'] = Variable<int>(endMs.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('PlayedStretchesCompanion(')
          ..write('bookId: $bookId, ')
          ..write('startMs: $startMs, ')
          ..write('endMs: $endMs, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $HeardBeforeAnswersTable extends HeardBeforeAnswers
    with TableInfo<$HeardBeforeAnswersTable, HeardBeforeAnswerRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HeardBeforeAnswersTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _heardMeta = const VerificationMeta('heard');
  @override
  late final GeneratedColumn<bool> heard = GeneratedColumn<bool>(
    'heard',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("heard" IN (0, 1))',
    ),
  );
  @override
  List<GeneratedColumn> get $columns => [bookId, heard];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'heard_before_answers';
  @override
  VerificationContext validateIntegrity(
    Insertable<HeardBeforeAnswerRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('heard')) {
      context.handle(
        _heardMeta,
        heard.isAcceptableOrUnknown(data['heard']!, _heardMeta),
      );
    } else if (isInserting) {
      context.missing(_heardMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  HeardBeforeAnswerRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HeardBeforeAnswerRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      heard: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}heard'],
      )!,
    );
  }

  @override
  $HeardBeforeAnswersTable createAlias(String alias) {
    return $HeardBeforeAnswersTable(attachedDatabase, alias);
  }
}

class HeardBeforeAnswerRow extends DataClass
    implements Insertable<HeardBeforeAnswerRow> {
  /// The book.
  final String bookId;

  /// The answer.
  final bool heard;
  const HeardBeforeAnswerRow({required this.bookId, required this.heard});
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['heard'] = Variable<bool>(heard);
    return map;
  }

  HeardBeforeAnswersCompanion toCompanion(bool nullToAbsent) {
    return HeardBeforeAnswersCompanion(
      bookId: Value(bookId),
      heard: Value(heard),
    );
  }

  factory HeardBeforeAnswerRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HeardBeforeAnswerRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      heard: serializer.fromJson<bool>(json['heard']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'heard': serializer.toJson<bool>(heard),
    };
  }

  HeardBeforeAnswerRow copyWith({String? bookId, bool? heard}) =>
      HeardBeforeAnswerRow(
        bookId: bookId ?? this.bookId,
        heard: heard ?? this.heard,
      );
  HeardBeforeAnswerRow copyWithCompanion(HeardBeforeAnswersCompanion data) {
    return HeardBeforeAnswerRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      heard: data.heard.present ? data.heard.value : this.heard,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HeardBeforeAnswerRow(')
          ..write('bookId: $bookId, ')
          ..write('heard: $heard')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(bookId, heard);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HeardBeforeAnswerRow &&
          other.bookId == this.bookId &&
          other.heard == this.heard);
}

class HeardBeforeAnswersCompanion
    extends UpdateCompanion<HeardBeforeAnswerRow> {
  final Value<String> bookId;
  final Value<bool> heard;
  final Value<int> rowid;
  const HeardBeforeAnswersCompanion({
    this.bookId = const Value.absent(),
    this.heard = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HeardBeforeAnswersCompanion.insert({
    required String bookId,
    required bool heard,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       heard = Value(heard);
  static Insertable<HeardBeforeAnswerRow> custom({
    Expression<String>? bookId,
    Expression<bool>? heard,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (heard != null) 'heard': heard,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HeardBeforeAnswersCompanion copyWith({
    Value<String>? bookId,
    Value<bool>? heard,
    Value<int>? rowid,
  }) {
    return HeardBeforeAnswersCompanion(
      bookId: bookId ?? this.bookId,
      heard: heard ?? this.heard,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (heard.present) {
      map['heard'] = Variable<bool>(heard.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HeardBeforeAnswersCompanion(')
          ..write('bookId: $bookId, ')
          ..write('heard: $heard, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $BookSummariesTable extends BookSummaries
    with TableInfo<$BookSummariesTable, BookSummaryRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $BookSummariesTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _kindMeta = const VerificationMeta('kind');
  @override
  late final GeneratedColumn<String> kind = GeneratedColumn<String>(
    'kind',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>(
      "\"kind\" IN ('chapter', 'storySoFar', 'character', 'place')",
    ),
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _subjectMeta = const VerificationMeta(
    'subject',
  );
  @override
  late final GeneratedColumn<String> subject = GeneratedColumn<String>(
    'subject',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _nameMeta = const VerificationMeta('name');
  @override
  late final GeneratedColumn<String> name = GeneratedColumn<String>(
    'name',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _audioChapterMeta = const VerificationMeta(
    'audioChapter',
  );
  @override
  late final GeneratedColumn<int> audioChapter = GeneratedColumn<int>(
    'audio_chapter',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"audio_chapter" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _textChapterMeta = const VerificationMeta(
    'textChapter',
  );
  @override
  late final GeneratedColumn<int> textChapter = GeneratedColumn<int>(
    'text_chapter',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"text_chapter" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _blockEndMeta = const VerificationMeta(
    'blockEnd',
  );
  @override
  late final GeneratedColumn<int> blockEnd = GeneratedColumn<int>(
    'block_end',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"block_end" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fingerprintMeta = const VerificationMeta(
    'fingerprint',
  );
  @override
  late final GeneratedColumn<String> fingerprint = GeneratedColumn<String>(
    'fingerprint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    kind,
    subject,
    name,
    audioChapter,
    textChapter,
    blockEnd,
    model,
    fingerprint,
    body,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'book_summaries';
  @override
  VerificationContext validateIntegrity(
    Insertable<BookSummaryRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('kind')) {
      context.handle(
        _kindMeta,
        kind.isAcceptableOrUnknown(data['kind']!, _kindMeta),
      );
    } else if (isInserting) {
      context.missing(_kindMeta);
    }
    if (data.containsKey('subject')) {
      context.handle(
        _subjectMeta,
        subject.isAcceptableOrUnknown(data['subject']!, _subjectMeta),
      );
    } else if (isInserting) {
      context.missing(_subjectMeta);
    }
    if (data.containsKey('name')) {
      context.handle(
        _nameMeta,
        name.isAcceptableOrUnknown(data['name']!, _nameMeta),
      );
    }
    if (data.containsKey('audio_chapter')) {
      context.handle(
        _audioChapterMeta,
        audioChapter.isAcceptableOrUnknown(
          data['audio_chapter']!,
          _audioChapterMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_audioChapterMeta);
    }
    if (data.containsKey('text_chapter')) {
      context.handle(
        _textChapterMeta,
        textChapter.isAcceptableOrUnknown(
          data['text_chapter']!,
          _textChapterMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_textChapterMeta);
    }
    if (data.containsKey('block_end')) {
      context.handle(
        _blockEndMeta,
        blockEnd.isAcceptableOrUnknown(data['block_end']!, _blockEndMeta),
      );
    } else if (isInserting) {
      context.missing(_blockEndMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('fingerprint')) {
      context.handle(
        _fingerprintMeta,
        fingerprint.isAcceptableOrUnknown(
          data['fingerprint']!,
          _fingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fingerprintMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, kind, subject};
  @override
  BookSummaryRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return BookSummaryRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      kind: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}kind'],
      )!,
      subject: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}subject'],
      )!,
      name: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}name'],
      ),
      audioChapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}audio_chapter'],
      )!,
      textChapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}text_chapter'],
      )!,
      blockEnd: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}block_end'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      fingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fingerprint'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $BookSummariesTable createAlias(String alias) {
    return $BookSummariesTable(attachedDatabase, alias);
  }
}

class BookSummaryRow extends DataClass implements Insertable<BookSummaryRow> {
  /// The book.
  final String bookId;

  /// What was summarised: the name of a `SummaryKind`.
  final String kind;

  /// Which one: the text chapter's index, the folded name, or empty for the
  /// story so far.
  final String subject;

  /// The name as the user wrote it, for a character or place.
  final String? name;

  /// How far it reaches: the audio chapter, ...
  final int audioChapter;

  /// ... the text chapter ...
  final int textChapter;

  /// ... and the first block of it that is not covered.
  final int blockEnd;

  /// The model that made it.
  final String model;

  /// Fingerprint of the text it was made from.
  final String fingerprint;

  /// The summary.
  final String body;

  /// When it was made.
  final DateTime createdAt;
  const BookSummaryRow({
    required this.bookId,
    required this.kind,
    required this.subject,
    this.name,
    required this.audioChapter,
    required this.textChapter,
    required this.blockEnd,
    required this.model,
    required this.fingerprint,
    required this.body,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['kind'] = Variable<String>(kind);
    map['subject'] = Variable<String>(subject);
    if (!nullToAbsent || name != null) {
      map['name'] = Variable<String>(name);
    }
    map['audio_chapter'] = Variable<int>(audioChapter);
    map['text_chapter'] = Variable<int>(textChapter);
    map['block_end'] = Variable<int>(blockEnd);
    map['model'] = Variable<String>(model);
    map['fingerprint'] = Variable<String>(fingerprint);
    map['body'] = Variable<String>(body);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  BookSummariesCompanion toCompanion(bool nullToAbsent) {
    return BookSummariesCompanion(
      bookId: Value(bookId),
      kind: Value(kind),
      subject: Value(subject),
      name: name == null && nullToAbsent ? const Value.absent() : Value(name),
      audioChapter: Value(audioChapter),
      textChapter: Value(textChapter),
      blockEnd: Value(blockEnd),
      model: Value(model),
      fingerprint: Value(fingerprint),
      body: Value(body),
      createdAt: Value(createdAt),
    );
  }

  factory BookSummaryRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return BookSummaryRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      kind: serializer.fromJson<String>(json['kind']),
      subject: serializer.fromJson<String>(json['subject']),
      name: serializer.fromJson<String?>(json['name']),
      audioChapter: serializer.fromJson<int>(json['audioChapter']),
      textChapter: serializer.fromJson<int>(json['textChapter']),
      blockEnd: serializer.fromJson<int>(json['blockEnd']),
      model: serializer.fromJson<String>(json['model']),
      fingerprint: serializer.fromJson<String>(json['fingerprint']),
      body: serializer.fromJson<String>(json['body']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'kind': serializer.toJson<String>(kind),
      'subject': serializer.toJson<String>(subject),
      'name': serializer.toJson<String?>(name),
      'audioChapter': serializer.toJson<int>(audioChapter),
      'textChapter': serializer.toJson<int>(textChapter),
      'blockEnd': serializer.toJson<int>(blockEnd),
      'model': serializer.toJson<String>(model),
      'fingerprint': serializer.toJson<String>(fingerprint),
      'body': serializer.toJson<String>(body),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  BookSummaryRow copyWith({
    String? bookId,
    String? kind,
    String? subject,
    Value<String?> name = const Value.absent(),
    int? audioChapter,
    int? textChapter,
    int? blockEnd,
    String? model,
    String? fingerprint,
    String? body,
    DateTime? createdAt,
  }) => BookSummaryRow(
    bookId: bookId ?? this.bookId,
    kind: kind ?? this.kind,
    subject: subject ?? this.subject,
    name: name.present ? name.value : this.name,
    audioChapter: audioChapter ?? this.audioChapter,
    textChapter: textChapter ?? this.textChapter,
    blockEnd: blockEnd ?? this.blockEnd,
    model: model ?? this.model,
    fingerprint: fingerprint ?? this.fingerprint,
    body: body ?? this.body,
    createdAt: createdAt ?? this.createdAt,
  );
  BookSummaryRow copyWithCompanion(BookSummariesCompanion data) {
    return BookSummaryRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      kind: data.kind.present ? data.kind.value : this.kind,
      subject: data.subject.present ? data.subject.value : this.subject,
      name: data.name.present ? data.name.value : this.name,
      audioChapter: data.audioChapter.present
          ? data.audioChapter.value
          : this.audioChapter,
      textChapter: data.textChapter.present
          ? data.textChapter.value
          : this.textChapter,
      blockEnd: data.blockEnd.present ? data.blockEnd.value : this.blockEnd,
      model: data.model.present ? data.model.value : this.model,
      fingerprint: data.fingerprint.present
          ? data.fingerprint.value
          : this.fingerprint,
      body: data.body.present ? data.body.value : this.body,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('BookSummaryRow(')
          ..write('bookId: $bookId, ')
          ..write('kind: $kind, ')
          ..write('subject: $subject, ')
          ..write('name: $name, ')
          ..write('audioChapter: $audioChapter, ')
          ..write('textChapter: $textChapter, ')
          ..write('blockEnd: $blockEnd, ')
          ..write('model: $model, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    kind,
    subject,
    name,
    audioChapter,
    textChapter,
    blockEnd,
    model,
    fingerprint,
    body,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is BookSummaryRow &&
          other.bookId == this.bookId &&
          other.kind == this.kind &&
          other.subject == this.subject &&
          other.name == this.name &&
          other.audioChapter == this.audioChapter &&
          other.textChapter == this.textChapter &&
          other.blockEnd == this.blockEnd &&
          other.model == this.model &&
          other.fingerprint == this.fingerprint &&
          other.body == this.body &&
          other.createdAt == this.createdAt);
}

class BookSummariesCompanion extends UpdateCompanion<BookSummaryRow> {
  final Value<String> bookId;
  final Value<String> kind;
  final Value<String> subject;
  final Value<String?> name;
  final Value<int> audioChapter;
  final Value<int> textChapter;
  final Value<int> blockEnd;
  final Value<String> model;
  final Value<String> fingerprint;
  final Value<String> body;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const BookSummariesCompanion({
    this.bookId = const Value.absent(),
    this.kind = const Value.absent(),
    this.subject = const Value.absent(),
    this.name = const Value.absent(),
    this.audioChapter = const Value.absent(),
    this.textChapter = const Value.absent(),
    this.blockEnd = const Value.absent(),
    this.model = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.body = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  BookSummariesCompanion.insert({
    required String bookId,
    required String kind,
    required String subject,
    this.name = const Value.absent(),
    required int audioChapter,
    required int textChapter,
    required int blockEnd,
    required String model,
    required String fingerprint,
    required String body,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       kind = Value(kind),
       subject = Value(subject),
       audioChapter = Value(audioChapter),
       textChapter = Value(textChapter),
       blockEnd = Value(blockEnd),
       model = Value(model),
       fingerprint = Value(fingerprint),
       body = Value(body),
       createdAt = Value(createdAt);
  static Insertable<BookSummaryRow> custom({
    Expression<String>? bookId,
    Expression<String>? kind,
    Expression<String>? subject,
    Expression<String>? name,
    Expression<int>? audioChapter,
    Expression<int>? textChapter,
    Expression<int>? blockEnd,
    Expression<String>? model,
    Expression<String>? fingerprint,
    Expression<String>? body,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (kind != null) 'kind': kind,
      if (subject != null) 'subject': subject,
      if (name != null) 'name': name,
      if (audioChapter != null) 'audio_chapter': audioChapter,
      if (textChapter != null) 'text_chapter': textChapter,
      if (blockEnd != null) 'block_end': blockEnd,
      if (model != null) 'model': model,
      if (fingerprint != null) 'fingerprint': fingerprint,
      if (body != null) 'body': body,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  BookSummariesCompanion copyWith({
    Value<String>? bookId,
    Value<String>? kind,
    Value<String>? subject,
    Value<String?>? name,
    Value<int>? audioChapter,
    Value<int>? textChapter,
    Value<int>? blockEnd,
    Value<String>? model,
    Value<String>? fingerprint,
    Value<String>? body,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return BookSummariesCompanion(
      bookId: bookId ?? this.bookId,
      kind: kind ?? this.kind,
      subject: subject ?? this.subject,
      name: name ?? this.name,
      audioChapter: audioChapter ?? this.audioChapter,
      textChapter: textChapter ?? this.textChapter,
      blockEnd: blockEnd ?? this.blockEnd,
      model: model ?? this.model,
      fingerprint: fingerprint ?? this.fingerprint,
      body: body ?? this.body,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (kind.present) {
      map['kind'] = Variable<String>(kind.value);
    }
    if (subject.present) {
      map['subject'] = Variable<String>(subject.value);
    }
    if (name.present) {
      map['name'] = Variable<String>(name.value);
    }
    if (audioChapter.present) {
      map['audio_chapter'] = Variable<int>(audioChapter.value);
    }
    if (textChapter.present) {
      map['text_chapter'] = Variable<int>(textChapter.value);
    }
    if (blockEnd.present) {
      map['block_end'] = Variable<int>(blockEnd.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (fingerprint.present) {
      map['fingerprint'] = Variable<String>(fingerprint.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('BookSummariesCompanion(')
          ..write('bookId: $bookId, ')
          ..write('kind: $kind, ')
          ..write('subject: $subject, ')
          ..write('name: $name, ')
          ..write('audioChapter: $audioChapter, ')
          ..write('textChapter: $textChapter, ')
          ..write('blockEnd: $blockEnd, ')
          ..write('model: $model, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $ChapterNameRowsTable extends ChapterNameRows
    with TableInfo<$ChapterNameRowsTable, ChapterNamesRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $ChapterNameRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _textChapterMeta = const VerificationMeta(
    'textChapter',
  );
  @override
  late final GeneratedColumn<int> textChapter = GeneratedColumn<int>(
    'text_chapter',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"text_chapter" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _audioChapterMeta = const VerificationMeta(
    'audioChapter',
  );
  @override
  late final GeneratedColumn<int> audioChapter = GeneratedColumn<int>(
    'audio_chapter',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"audio_chapter" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _blockEndMeta = const VerificationMeta(
    'blockEnd',
  );
  @override
  late final GeneratedColumn<int> blockEnd = GeneratedColumn<int>(
    'block_end',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"block_end" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fingerprintMeta = const VerificationMeta(
    'fingerprint',
  );
  @override
  late final GeneratedColumn<String> fingerprint = GeneratedColumn<String>(
    'fingerprint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    textChapter,
    audioChapter,
    blockEnd,
    model,
    fingerprint,
    body,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'chapter_names';
  @override
  VerificationContext validateIntegrity(
    Insertable<ChapterNamesRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('text_chapter')) {
      context.handle(
        _textChapterMeta,
        textChapter.isAcceptableOrUnknown(
          data['text_chapter']!,
          _textChapterMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_textChapterMeta);
    }
    if (data.containsKey('audio_chapter')) {
      context.handle(
        _audioChapterMeta,
        audioChapter.isAcceptableOrUnknown(
          data['audio_chapter']!,
          _audioChapterMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_audioChapterMeta);
    }
    if (data.containsKey('block_end')) {
      context.handle(
        _blockEndMeta,
        blockEnd.isAcceptableOrUnknown(data['block_end']!, _blockEndMeta),
      );
    } else if (isInserting) {
      context.missing(_blockEndMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('fingerprint')) {
      context.handle(
        _fingerprintMeta,
        fingerprint.isAcceptableOrUnknown(
          data['fingerprint']!,
          _fingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fingerprintMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId, textChapter};
  @override
  ChapterNamesRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return ChapterNamesRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      textChapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}text_chapter'],
      )!,
      audioChapter: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}audio_chapter'],
      )!,
      blockEnd: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}block_end'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      fingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fingerprint'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $ChapterNameRowsTable createAlias(String alias) {
    return $ChapterNameRowsTable(attachedDatabase, alias);
  }
}

class ChapterNamesRow extends DataClass implements Insertable<ChapterNamesRow> {
  /// The book.
  final String bookId;

  /// The text chapter's index.
  final int textChapter;

  /// How far the text reached: the audio chapter ...
  final int audioChapter;

  /// ... and the first block of the text chapter that was not part of it.
  final int blockEnd;

  /// The model that was asked.
  final String model;

  /// Fingerprint of the text and the instruction.
  final String fingerprint;

  /// The names as JSON.
  final String body;

  /// When they were found.
  final DateTime createdAt;
  const ChapterNamesRow({
    required this.bookId,
    required this.textChapter,
    required this.audioChapter,
    required this.blockEnd,
    required this.model,
    required this.fingerprint,
    required this.body,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['text_chapter'] = Variable<int>(textChapter);
    map['audio_chapter'] = Variable<int>(audioChapter);
    map['block_end'] = Variable<int>(blockEnd);
    map['model'] = Variable<String>(model);
    map['fingerprint'] = Variable<String>(fingerprint);
    map['body'] = Variable<String>(body);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  ChapterNameRowsCompanion toCompanion(bool nullToAbsent) {
    return ChapterNameRowsCompanion(
      bookId: Value(bookId),
      textChapter: Value(textChapter),
      audioChapter: Value(audioChapter),
      blockEnd: Value(blockEnd),
      model: Value(model),
      fingerprint: Value(fingerprint),
      body: Value(body),
      createdAt: Value(createdAt),
    );
  }

  factory ChapterNamesRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return ChapterNamesRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      textChapter: serializer.fromJson<int>(json['textChapter']),
      audioChapter: serializer.fromJson<int>(json['audioChapter']),
      blockEnd: serializer.fromJson<int>(json['blockEnd']),
      model: serializer.fromJson<String>(json['model']),
      fingerprint: serializer.fromJson<String>(json['fingerprint']),
      body: serializer.fromJson<String>(json['body']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'textChapter': serializer.toJson<int>(textChapter),
      'audioChapter': serializer.toJson<int>(audioChapter),
      'blockEnd': serializer.toJson<int>(blockEnd),
      'model': serializer.toJson<String>(model),
      'fingerprint': serializer.toJson<String>(fingerprint),
      'body': serializer.toJson<String>(body),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  ChapterNamesRow copyWith({
    String? bookId,
    int? textChapter,
    int? audioChapter,
    int? blockEnd,
    String? model,
    String? fingerprint,
    String? body,
    DateTime? createdAt,
  }) => ChapterNamesRow(
    bookId: bookId ?? this.bookId,
    textChapter: textChapter ?? this.textChapter,
    audioChapter: audioChapter ?? this.audioChapter,
    blockEnd: blockEnd ?? this.blockEnd,
    model: model ?? this.model,
    fingerprint: fingerprint ?? this.fingerprint,
    body: body ?? this.body,
    createdAt: createdAt ?? this.createdAt,
  );
  ChapterNamesRow copyWithCompanion(ChapterNameRowsCompanion data) {
    return ChapterNamesRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      textChapter: data.textChapter.present
          ? data.textChapter.value
          : this.textChapter,
      audioChapter: data.audioChapter.present
          ? data.audioChapter.value
          : this.audioChapter,
      blockEnd: data.blockEnd.present ? data.blockEnd.value : this.blockEnd,
      model: data.model.present ? data.model.value : this.model,
      fingerprint: data.fingerprint.present
          ? data.fingerprint.value
          : this.fingerprint,
      body: data.body.present ? data.body.value : this.body,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('ChapterNamesRow(')
          ..write('bookId: $bookId, ')
          ..write('textChapter: $textChapter, ')
          ..write('audioChapter: $audioChapter, ')
          ..write('blockEnd: $blockEnd, ')
          ..write('model: $model, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    bookId,
    textChapter,
    audioChapter,
    blockEnd,
    model,
    fingerprint,
    body,
    createdAt,
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is ChapterNamesRow &&
          other.bookId == this.bookId &&
          other.textChapter == this.textChapter &&
          other.audioChapter == this.audioChapter &&
          other.blockEnd == this.blockEnd &&
          other.model == this.model &&
          other.fingerprint == this.fingerprint &&
          other.body == this.body &&
          other.createdAt == this.createdAt);
}

class ChapterNameRowsCompanion extends UpdateCompanion<ChapterNamesRow> {
  final Value<String> bookId;
  final Value<int> textChapter;
  final Value<int> audioChapter;
  final Value<int> blockEnd;
  final Value<String> model;
  final Value<String> fingerprint;
  final Value<String> body;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const ChapterNameRowsCompanion({
    this.bookId = const Value.absent(),
    this.textChapter = const Value.absent(),
    this.audioChapter = const Value.absent(),
    this.blockEnd = const Value.absent(),
    this.model = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.body = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  ChapterNameRowsCompanion.insert({
    required String bookId,
    required int textChapter,
    required int audioChapter,
    required int blockEnd,
    required String model,
    required String fingerprint,
    required String body,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       textChapter = Value(textChapter),
       audioChapter = Value(audioChapter),
       blockEnd = Value(blockEnd),
       model = Value(model),
       fingerprint = Value(fingerprint),
       body = Value(body),
       createdAt = Value(createdAt);
  static Insertable<ChapterNamesRow> custom({
    Expression<String>? bookId,
    Expression<int>? textChapter,
    Expression<int>? audioChapter,
    Expression<int>? blockEnd,
    Expression<String>? model,
    Expression<String>? fingerprint,
    Expression<String>? body,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (textChapter != null) 'text_chapter': textChapter,
      if (audioChapter != null) 'audio_chapter': audioChapter,
      if (blockEnd != null) 'block_end': blockEnd,
      if (model != null) 'model': model,
      if (fingerprint != null) 'fingerprint': fingerprint,
      if (body != null) 'body': body,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  ChapterNameRowsCompanion copyWith({
    Value<String>? bookId,
    Value<int>? textChapter,
    Value<int>? audioChapter,
    Value<int>? blockEnd,
    Value<String>? model,
    Value<String>? fingerprint,
    Value<String>? body,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return ChapterNameRowsCompanion(
      bookId: bookId ?? this.bookId,
      textChapter: textChapter ?? this.textChapter,
      audioChapter: audioChapter ?? this.audioChapter,
      blockEnd: blockEnd ?? this.blockEnd,
      model: model ?? this.model,
      fingerprint: fingerprint ?? this.fingerprint,
      body: body ?? this.body,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (textChapter.present) {
      map['text_chapter'] = Variable<int>(textChapter.value);
    }
    if (audioChapter.present) {
      map['audio_chapter'] = Variable<int>(audioChapter.value);
    }
    if (blockEnd.present) {
      map['block_end'] = Variable<int>(blockEnd.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (fingerprint.present) {
      map['fingerprint'] = Variable<String>(fingerprint.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('ChapterNameRowsCompanion(')
          ..write('bookId: $bookId, ')
          ..write('textChapter: $textChapter, ')
          ..write('audioChapter: $audioChapter, ')
          ..write('blockEnd: $blockEnd, ')
          ..write('model: $model, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $JoinedNameRowsTable extends JoinedNameRows
    with TableInfo<$JoinedNameRowsTable, JoinedNamesRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $JoinedNameRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _modelMeta = const VerificationMeta('model');
  @override
  late final GeneratedColumn<String> model = GeneratedColumn<String>(
    'model',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _fingerprintMeta = const VerificationMeta(
    'fingerprint',
  );
  @override
  late final GeneratedColumn<String> fingerprint = GeneratedColumn<String>(
    'fingerprint',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<String> body = GeneratedColumn<String>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _createdAtMeta = const VerificationMeta(
    'createdAt',
  );
  @override
  late final GeneratedColumn<DateTime> createdAt = GeneratedColumn<DateTime>(
    'created_at',
    aliasedName,
    false,
    type: DriftSqlType.dateTime,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    model,
    fingerprint,
    body,
    createdAt,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'joined_names';
  @override
  VerificationContext validateIntegrity(
    Insertable<JoinedNamesRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('model')) {
      context.handle(
        _modelMeta,
        model.isAcceptableOrUnknown(data['model']!, _modelMeta),
      );
    } else if (isInserting) {
      context.missing(_modelMeta);
    }
    if (data.containsKey('fingerprint')) {
      context.handle(
        _fingerprintMeta,
        fingerprint.isAcceptableOrUnknown(
          data['fingerprint']!,
          _fingerprintMeta,
        ),
      );
    } else if (isInserting) {
      context.missing(_fingerprintMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    if (data.containsKey('created_at')) {
      context.handle(
        _createdAtMeta,
        createdAt.isAcceptableOrUnknown(data['created_at']!, _createdAtMeta),
      );
    } else if (isInserting) {
      context.missing(_createdAtMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  JoinedNamesRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return JoinedNamesRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      model: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}model'],
      )!,
      fingerprint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}fingerprint'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}body'],
      )!,
      createdAt: attachedDatabase.typeMapping.read(
        DriftSqlType.dateTime,
        data['${effectivePrefix}created_at'],
      )!,
    );
  }

  @override
  $JoinedNameRowsTable createAlias(String alias) {
    return $JoinedNameRowsTable(attachedDatabase, alias);
  }
}

class JoinedNamesRow extends DataClass implements Insertable<JoinedNamesRow> {
  /// The book.
  final String bookId;

  /// The model that joined them.
  final String model;

  /// Fingerprint of the chapters they are from and the instruction.
  final String fingerprint;

  /// The chapters and the joined names as JSON.
  final String body;

  /// When they were joined.
  final DateTime createdAt;
  const JoinedNamesRow({
    required this.bookId,
    required this.model,
    required this.fingerprint,
    required this.body,
    required this.createdAt,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['model'] = Variable<String>(model);
    map['fingerprint'] = Variable<String>(fingerprint);
    map['body'] = Variable<String>(body);
    map['created_at'] = Variable<DateTime>(createdAt);
    return map;
  }

  JoinedNameRowsCompanion toCompanion(bool nullToAbsent) {
    return JoinedNameRowsCompanion(
      bookId: Value(bookId),
      model: Value(model),
      fingerprint: Value(fingerprint),
      body: Value(body),
      createdAt: Value(createdAt),
    );
  }

  factory JoinedNamesRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return JoinedNamesRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      model: serializer.fromJson<String>(json['model']),
      fingerprint: serializer.fromJson<String>(json['fingerprint']),
      body: serializer.fromJson<String>(json['body']),
      createdAt: serializer.fromJson<DateTime>(json['createdAt']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'model': serializer.toJson<String>(model),
      'fingerprint': serializer.toJson<String>(fingerprint),
      'body': serializer.toJson<String>(body),
      'createdAt': serializer.toJson<DateTime>(createdAt),
    };
  }

  JoinedNamesRow copyWith({
    String? bookId,
    String? model,
    String? fingerprint,
    String? body,
    DateTime? createdAt,
  }) => JoinedNamesRow(
    bookId: bookId ?? this.bookId,
    model: model ?? this.model,
    fingerprint: fingerprint ?? this.fingerprint,
    body: body ?? this.body,
    createdAt: createdAt ?? this.createdAt,
  );
  JoinedNamesRow copyWithCompanion(JoinedNameRowsCompanion data) {
    return JoinedNamesRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      model: data.model.present ? data.model.value : this.model,
      fingerprint: data.fingerprint.present
          ? data.fingerprint.value
          : this.fingerprint,
      body: data.body.present ? data.body.value : this.body,
      createdAt: data.createdAt.present ? data.createdAt.value : this.createdAt,
    );
  }

  @override
  String toString() {
    return (StringBuffer('JoinedNamesRow(')
          ..write('bookId: $bookId, ')
          ..write('model: $model, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(bookId, model, fingerprint, body, createdAt);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is JoinedNamesRow &&
          other.bookId == this.bookId &&
          other.model == this.model &&
          other.fingerprint == this.fingerprint &&
          other.body == this.body &&
          other.createdAt == this.createdAt);
}

class JoinedNameRowsCompanion extends UpdateCompanion<JoinedNamesRow> {
  final Value<String> bookId;
  final Value<String> model;
  final Value<String> fingerprint;
  final Value<String> body;
  final Value<DateTime> createdAt;
  final Value<int> rowid;
  const JoinedNameRowsCompanion({
    this.bookId = const Value.absent(),
    this.model = const Value.absent(),
    this.fingerprint = const Value.absent(),
    this.body = const Value.absent(),
    this.createdAt = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  JoinedNameRowsCompanion.insert({
    required String bookId,
    required String model,
    required String fingerprint,
    required String body,
    required DateTime createdAt,
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       model = Value(model),
       fingerprint = Value(fingerprint),
       body = Value(body),
       createdAt = Value(createdAt);
  static Insertable<JoinedNamesRow> custom({
    Expression<String>? bookId,
    Expression<String>? model,
    Expression<String>? fingerprint,
    Expression<String>? body,
    Expression<DateTime>? createdAt,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (model != null) 'model': model,
      if (fingerprint != null) 'fingerprint': fingerprint,
      if (body != null) 'body': body,
      if (createdAt != null) 'created_at': createdAt,
      if (rowid != null) 'rowid': rowid,
    });
  }

  JoinedNameRowsCompanion copyWith({
    Value<String>? bookId,
    Value<String>? model,
    Value<String>? fingerprint,
    Value<String>? body,
    Value<DateTime>? createdAt,
    Value<int>? rowid,
  }) {
    return JoinedNameRowsCompanion(
      bookId: bookId ?? this.bookId,
      model: model ?? this.model,
      fingerprint: fingerprint ?? this.fingerprint,
      body: body ?? this.body,
      createdAt: createdAt ?? this.createdAt,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (model.present) {
      map['model'] = Variable<String>(model.value);
    }
    if (fingerprint.present) {
      map['fingerprint'] = Variable<String>(fingerprint.value);
    }
    if (body.present) {
      map['body'] = Variable<String>(body.value);
    }
    if (createdAt.present) {
      map['created_at'] = Variable<DateTime>(createdAt.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('JoinedNameRowsCompanion(')
          ..write('bookId: $bookId, ')
          ..write('model: $model, ')
          ..write('fingerprint: $fingerprint, ')
          ..write('body: $body, ')
          ..write('createdAt: $createdAt, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AudioTextMapBooksTable extends AudioTextMapBooks
    with TableInfo<$AudioTextMapBooksTable, AudioTextMapBookRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AudioTextMapBooksTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES items (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _textIdMeta = const VerificationMeta('textId');
  @override
  late final GeneratedColumn<String> textId = GeneratedColumn<String>(
    'text_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES companion_texts (id) ON UPDATE CASCADE ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _textPrintMeta = const VerificationMeta(
    'textPrint',
  );
  @override
  late final GeneratedColumn<String> textPrint = GeneratedColumn<String>(
    'text_print',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _stoppedMeta = const VerificationMeta(
    'stopped',
  );
  @override
  late final GeneratedColumn<bool> stopped = GeneratedColumn<bool>(
    'stopped',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("stopped" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _refusalMeta = const VerificationMeta(
    'refusal',
  );
  @override
  late final GeneratedColumn<String> refusal = GeneratedColumn<String>(
    'refusal',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _refusedAudioMeta = const VerificationMeta(
    'refusedAudio',
  );
  @override
  late final GeneratedColumn<String> refusedAudio = GeneratedColumn<String>(
    'refused_audio',
    aliasedName,
    true,
    type: DriftSqlType.string,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    bookId,
    textId,
    textPrint,
    stopped,
    refusal,
    refusedAudio,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'audio_text_map_books';
  @override
  VerificationContext validateIntegrity(
    Insertable<AudioTextMapBookRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('text_id')) {
      context.handle(
        _textIdMeta,
        textId.isAcceptableOrUnknown(data['text_id']!, _textIdMeta),
      );
    } else if (isInserting) {
      context.missing(_textIdMeta);
    }
    if (data.containsKey('text_print')) {
      context.handle(
        _textPrintMeta,
        textPrint.isAcceptableOrUnknown(data['text_print']!, _textPrintMeta),
      );
    } else if (isInserting) {
      context.missing(_textPrintMeta);
    }
    if (data.containsKey('stopped')) {
      context.handle(
        _stoppedMeta,
        stopped.isAcceptableOrUnknown(data['stopped']!, _stoppedMeta),
      );
    }
    if (data.containsKey('refusal')) {
      context.handle(
        _refusalMeta,
        refusal.isAcceptableOrUnknown(data['refusal']!, _refusalMeta),
      );
    }
    if (data.containsKey('refused_audio')) {
      context.handle(
        _refusedAudioMeta,
        refusedAudio.isAcceptableOrUnknown(
          data['refused_audio']!,
          _refusedAudioMeta,
        ),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {bookId};
  @override
  AudioTextMapBookRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AudioTextMapBookRow(
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      textId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_id'],
      )!,
      textPrint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}text_print'],
      )!,
      stopped: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}stopped'],
      )!,
      refusal: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}refusal'],
      ),
      refusedAudio: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}refused_audio'],
      ),
    );
  }

  @override
  $AudioTextMapBooksTable createAlias(String alias) {
    return $AudioTextMapBooksTable(attachedDatabase, alias);
  }
}

class AudioTextMapBookRow extends DataClass
    implements Insertable<AudioTextMapBookRow> {
  /// The book.
  final String bookId;

  /// Its text. Follows when the same text gets its file again under a new id.
  final String textId;

  /// Fingerprint of the text the work is for.
  final String textPrint;

  /// Whether the listener stopped the work.
  final bool stopped;

  /// Why text and audio do not fit: the name of a `MapRefusal`, or null.
  final String? refusal;

  /// Fingerprint of all audio files the refusal is about.
  final String? refusedAudio;
  const AudioTextMapBookRow({
    required this.bookId,
    required this.textId,
    required this.textPrint,
    required this.stopped,
    this.refusal,
    this.refusedAudio,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['book_id'] = Variable<String>(bookId);
    map['text_id'] = Variable<String>(textId);
    map['text_print'] = Variable<String>(textPrint);
    map['stopped'] = Variable<bool>(stopped);
    if (!nullToAbsent || refusal != null) {
      map['refusal'] = Variable<String>(refusal);
    }
    if (!nullToAbsent || refusedAudio != null) {
      map['refused_audio'] = Variable<String>(refusedAudio);
    }
    return map;
  }

  AudioTextMapBooksCompanion toCompanion(bool nullToAbsent) {
    return AudioTextMapBooksCompanion(
      bookId: Value(bookId),
      textId: Value(textId),
      textPrint: Value(textPrint),
      stopped: Value(stopped),
      refusal: refusal == null && nullToAbsent
          ? const Value.absent()
          : Value(refusal),
      refusedAudio: refusedAudio == null && nullToAbsent
          ? const Value.absent()
          : Value(refusedAudio),
    );
  }

  factory AudioTextMapBookRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AudioTextMapBookRow(
      bookId: serializer.fromJson<String>(json['bookId']),
      textId: serializer.fromJson<String>(json['textId']),
      textPrint: serializer.fromJson<String>(json['textPrint']),
      stopped: serializer.fromJson<bool>(json['stopped']),
      refusal: serializer.fromJson<String?>(json['refusal']),
      refusedAudio: serializer.fromJson<String?>(json['refusedAudio']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'bookId': serializer.toJson<String>(bookId),
      'textId': serializer.toJson<String>(textId),
      'textPrint': serializer.toJson<String>(textPrint),
      'stopped': serializer.toJson<bool>(stopped),
      'refusal': serializer.toJson<String?>(refusal),
      'refusedAudio': serializer.toJson<String?>(refusedAudio),
    };
  }

  AudioTextMapBookRow copyWith({
    String? bookId,
    String? textId,
    String? textPrint,
    bool? stopped,
    Value<String?> refusal = const Value.absent(),
    Value<String?> refusedAudio = const Value.absent(),
  }) => AudioTextMapBookRow(
    bookId: bookId ?? this.bookId,
    textId: textId ?? this.textId,
    textPrint: textPrint ?? this.textPrint,
    stopped: stopped ?? this.stopped,
    refusal: refusal.present ? refusal.value : this.refusal,
    refusedAudio: refusedAudio.present ? refusedAudio.value : this.refusedAudio,
  );
  AudioTextMapBookRow copyWithCompanion(AudioTextMapBooksCompanion data) {
    return AudioTextMapBookRow(
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      textId: data.textId.present ? data.textId.value : this.textId,
      textPrint: data.textPrint.present ? data.textPrint.value : this.textPrint,
      stopped: data.stopped.present ? data.stopped.value : this.stopped,
      refusal: data.refusal.present ? data.refusal.value : this.refusal,
      refusedAudio: data.refusedAudio.present
          ? data.refusedAudio.value
          : this.refusedAudio,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AudioTextMapBookRow(')
          ..write('bookId: $bookId, ')
          ..write('textId: $textId, ')
          ..write('textPrint: $textPrint, ')
          ..write('stopped: $stopped, ')
          ..write('refusal: $refusal, ')
          ..write('refusedAudio: $refusedAudio')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(bookId, textId, textPrint, stopped, refusal, refusedAudio);
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AudioTextMapBookRow &&
          other.bookId == this.bookId &&
          other.textId == this.textId &&
          other.textPrint == this.textPrint &&
          other.stopped == this.stopped &&
          other.refusal == this.refusal &&
          other.refusedAudio == this.refusedAudio);
}

class AudioTextMapBooksCompanion extends UpdateCompanion<AudioTextMapBookRow> {
  final Value<String> bookId;
  final Value<String> textId;
  final Value<String> textPrint;
  final Value<bool> stopped;
  final Value<String?> refusal;
  final Value<String?> refusedAudio;
  final Value<int> rowid;
  const AudioTextMapBooksCompanion({
    this.bookId = const Value.absent(),
    this.textId = const Value.absent(),
    this.textPrint = const Value.absent(),
    this.stopped = const Value.absent(),
    this.refusal = const Value.absent(),
    this.refusedAudio = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AudioTextMapBooksCompanion.insert({
    required String bookId,
    required String textId,
    required String textPrint,
    this.stopped = const Value.absent(),
    this.refusal = const Value.absent(),
    this.refusedAudio = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : bookId = Value(bookId),
       textId = Value(textId),
       textPrint = Value(textPrint);
  static Insertable<AudioTextMapBookRow> custom({
    Expression<String>? bookId,
    Expression<String>? textId,
    Expression<String>? textPrint,
    Expression<bool>? stopped,
    Expression<String>? refusal,
    Expression<String>? refusedAudio,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (bookId != null) 'book_id': bookId,
      if (textId != null) 'text_id': textId,
      if (textPrint != null) 'text_print': textPrint,
      if (stopped != null) 'stopped': stopped,
      if (refusal != null) 'refusal': refusal,
      if (refusedAudio != null) 'refused_audio': refusedAudio,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AudioTextMapBooksCompanion copyWith({
    Value<String>? bookId,
    Value<String>? textId,
    Value<String>? textPrint,
    Value<bool>? stopped,
    Value<String?>? refusal,
    Value<String?>? refusedAudio,
    Value<int>? rowid,
  }) {
    return AudioTextMapBooksCompanion(
      bookId: bookId ?? this.bookId,
      textId: textId ?? this.textId,
      textPrint: textPrint ?? this.textPrint,
      stopped: stopped ?? this.stopped,
      refusal: refusal ?? this.refusal,
      refusedAudio: refusedAudio ?? this.refusedAudio,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (textId.present) {
      map['text_id'] = Variable<String>(textId.value);
    }
    if (textPrint.present) {
      map['text_print'] = Variable<String>(textPrint.value);
    }
    if (stopped.present) {
      map['stopped'] = Variable<bool>(stopped.value);
    }
    if (refusal.present) {
      map['refusal'] = Variable<String>(refusal.value);
    }
    if (refusedAudio.present) {
      map['refused_audio'] = Variable<String>(refusedAudio.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AudioTextMapBooksCompanion(')
          ..write('bookId: $bookId, ')
          ..write('textId: $textId, ')
          ..write('textPrint: $textPrint, ')
          ..write('stopped: $stopped, ')
          ..write('refusal: $refusal, ')
          ..write('refusedAudio: $refusedAudio, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $AudioTextMapsTable extends AudioTextMaps
    with TableInfo<$AudioTextMapsTable, AudioTextMapRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $AudioTextMapsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _partIdMeta = const VerificationMeta('partId');
  @override
  late final GeneratedColumn<String> partId = GeneratedColumn<String>(
    'part_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES book_parts (id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _bookIdMeta = const VerificationMeta('bookId');
  @override
  late final GeneratedColumn<String> bookId = GeneratedColumn<String>(
    'book_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES audio_text_map_books (book_id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _audioPrintMeta = const VerificationMeta(
    'audioPrint',
  );
  @override
  late final GeneratedColumn<String> audioPrint = GeneratedColumn<String>(
    'audio_print',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _doneMeta = const VerificationMeta('done');
  @override
  late final GeneratedColumn<bool> done = GeneratedColumn<bool>(
    'done',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("done" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _startsMeta = const VerificationMeta('starts');
  @override
  late final GeneratedColumn<int> starts = GeneratedColumn<int>(
    'starts',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"starts" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: false,
    defaultValue: const Constant(0),
  );
  static const VerificationMeta _leftOutMeta = const VerificationMeta(
    'leftOut',
  );
  @override
  late final GeneratedColumn<bool> leftOut = GeneratedColumn<bool>(
    'left_out',
    aliasedName,
    false,
    type: DriftSqlType.bool,
    requiredDuringInsert: false,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'CHECK ("left_out" IN (0, 1))',
    ),
    defaultValue: const Constant(false),
  );
  static const VerificationMeta _versionMeta = const VerificationMeta(
    'version',
  );
  @override
  late final GeneratedColumn<int> version = GeneratedColumn<int>(
    'version',
    aliasedName,
    true,
    type: DriftSqlType.int,
    requiredDuringInsert: false,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<Uint8List> body = GeneratedColumn<Uint8List>(
    'body',
    aliasedName,
    true,
    type: DriftSqlType.blob,
    requiredDuringInsert: false,
  );
  @override
  List<GeneratedColumn> get $columns => [
    partId,
    bookId,
    audioPrint,
    done,
    starts,
    leftOut,
    version,
    body,
  ];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'audio_text_maps';
  @override
  VerificationContext validateIntegrity(
    Insertable<AudioTextMapRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('part_id')) {
      context.handle(
        _partIdMeta,
        partId.isAcceptableOrUnknown(data['part_id']!, _partIdMeta),
      );
    } else if (isInserting) {
      context.missing(_partIdMeta);
    }
    if (data.containsKey('book_id')) {
      context.handle(
        _bookIdMeta,
        bookId.isAcceptableOrUnknown(data['book_id']!, _bookIdMeta),
      );
    } else if (isInserting) {
      context.missing(_bookIdMeta);
    }
    if (data.containsKey('audio_print')) {
      context.handle(
        _audioPrintMeta,
        audioPrint.isAcceptableOrUnknown(data['audio_print']!, _audioPrintMeta),
      );
    } else if (isInserting) {
      context.missing(_audioPrintMeta);
    }
    if (data.containsKey('done')) {
      context.handle(
        _doneMeta,
        done.isAcceptableOrUnknown(data['done']!, _doneMeta),
      );
    }
    if (data.containsKey('starts')) {
      context.handle(
        _startsMeta,
        starts.isAcceptableOrUnknown(data['starts']!, _startsMeta),
      );
    }
    if (data.containsKey('left_out')) {
      context.handle(
        _leftOutMeta,
        leftOut.isAcceptableOrUnknown(data['left_out']!, _leftOutMeta),
      );
    }
    if (data.containsKey('version')) {
      context.handle(
        _versionMeta,
        version.isAcceptableOrUnknown(data['version']!, _versionMeta),
      );
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {partId};
  @override
  AudioTextMapRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return AudioTextMapRow(
      partId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}part_id'],
      )!,
      bookId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}book_id'],
      )!,
      audioPrint: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}audio_print'],
      )!,
      done: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}done'],
      )!,
      starts: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}starts'],
      )!,
      leftOut: attachedDatabase.typeMapping.read(
        DriftSqlType.bool,
        data['${effectivePrefix}left_out'],
      )!,
      version: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}version'],
      ),
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}body'],
      ),
    );
  }

  @override
  $AudioTextMapsTable createAlias(String alias) {
    return $AudioTextMapsTable(attachedDatabase, alias);
  }
}

class AudioTextMapRow extends DataClass implements Insertable<AudioTextMapRow> {
  /// The audio file.
  final String partId;

  /// Its book.
  final String bookId;

  /// Fingerprint of the audio file.
  final String audioPrint;

  /// Whether all of the file was listened to and [body] is final. The words
  /// heard are gone then.
  final bool done;

  /// How often the work began since it last ended in order.
  final int starts;

  /// Whether the file is left out because it brought the app down.
  final bool leftOut;

  /// The `audioTextMapVersion` of [body]; null without one.
  final int? version;

  /// The map, as `encodeAudioTextMap` writes it: times and numbers of words,
  /// never words.
  final Uint8List? body;
  const AudioTextMapRow({
    required this.partId,
    required this.bookId,
    required this.audioPrint,
    required this.done,
    required this.starts,
    required this.leftOut,
    this.version,
    this.body,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['part_id'] = Variable<String>(partId);
    map['book_id'] = Variable<String>(bookId);
    map['audio_print'] = Variable<String>(audioPrint);
    map['done'] = Variable<bool>(done);
    map['starts'] = Variable<int>(starts);
    map['left_out'] = Variable<bool>(leftOut);
    if (!nullToAbsent || version != null) {
      map['version'] = Variable<int>(version);
    }
    if (!nullToAbsent || body != null) {
      map['body'] = Variable<Uint8List>(body);
    }
    return map;
  }

  AudioTextMapsCompanion toCompanion(bool nullToAbsent) {
    return AudioTextMapsCompanion(
      partId: Value(partId),
      bookId: Value(bookId),
      audioPrint: Value(audioPrint),
      done: Value(done),
      starts: Value(starts),
      leftOut: Value(leftOut),
      version: version == null && nullToAbsent
          ? const Value.absent()
          : Value(version),
      body: body == null && nullToAbsent ? const Value.absent() : Value(body),
    );
  }

  factory AudioTextMapRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return AudioTextMapRow(
      partId: serializer.fromJson<String>(json['partId']),
      bookId: serializer.fromJson<String>(json['bookId']),
      audioPrint: serializer.fromJson<String>(json['audioPrint']),
      done: serializer.fromJson<bool>(json['done']),
      starts: serializer.fromJson<int>(json['starts']),
      leftOut: serializer.fromJson<bool>(json['leftOut']),
      version: serializer.fromJson<int?>(json['version']),
      body: serializer.fromJson<Uint8List?>(json['body']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'partId': serializer.toJson<String>(partId),
      'bookId': serializer.toJson<String>(bookId),
      'audioPrint': serializer.toJson<String>(audioPrint),
      'done': serializer.toJson<bool>(done),
      'starts': serializer.toJson<int>(starts),
      'leftOut': serializer.toJson<bool>(leftOut),
      'version': serializer.toJson<int?>(version),
      'body': serializer.toJson<Uint8List?>(body),
    };
  }

  AudioTextMapRow copyWith({
    String? partId,
    String? bookId,
    String? audioPrint,
    bool? done,
    int? starts,
    bool? leftOut,
    Value<int?> version = const Value.absent(),
    Value<Uint8List?> body = const Value.absent(),
  }) => AudioTextMapRow(
    partId: partId ?? this.partId,
    bookId: bookId ?? this.bookId,
    audioPrint: audioPrint ?? this.audioPrint,
    done: done ?? this.done,
    starts: starts ?? this.starts,
    leftOut: leftOut ?? this.leftOut,
    version: version.present ? version.value : this.version,
    body: body.present ? body.value : this.body,
  );
  AudioTextMapRow copyWithCompanion(AudioTextMapsCompanion data) {
    return AudioTextMapRow(
      partId: data.partId.present ? data.partId.value : this.partId,
      bookId: data.bookId.present ? data.bookId.value : this.bookId,
      audioPrint: data.audioPrint.present
          ? data.audioPrint.value
          : this.audioPrint,
      done: data.done.present ? data.done.value : this.done,
      starts: data.starts.present ? data.starts.value : this.starts,
      leftOut: data.leftOut.present ? data.leftOut.value : this.leftOut,
      version: data.version.present ? data.version.value : this.version,
      body: data.body.present ? data.body.value : this.body,
    );
  }

  @override
  String toString() {
    return (StringBuffer('AudioTextMapRow(')
          ..write('partId: $partId, ')
          ..write('bookId: $bookId, ')
          ..write('audioPrint: $audioPrint, ')
          ..write('done: $done, ')
          ..write('starts: $starts, ')
          ..write('leftOut: $leftOut, ')
          ..write('version: $version, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode => Object.hash(
    partId,
    bookId,
    audioPrint,
    done,
    starts,
    leftOut,
    version,
    $driftBlobEquality.hash(body),
  );
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is AudioTextMapRow &&
          other.partId == this.partId &&
          other.bookId == this.bookId &&
          other.audioPrint == this.audioPrint &&
          other.done == this.done &&
          other.starts == this.starts &&
          other.leftOut == this.leftOut &&
          other.version == this.version &&
          $driftBlobEquality.equals(other.body, this.body));
}

class AudioTextMapsCompanion extends UpdateCompanion<AudioTextMapRow> {
  final Value<String> partId;
  final Value<String> bookId;
  final Value<String> audioPrint;
  final Value<bool> done;
  final Value<int> starts;
  final Value<bool> leftOut;
  final Value<int?> version;
  final Value<Uint8List?> body;
  final Value<int> rowid;
  const AudioTextMapsCompanion({
    this.partId = const Value.absent(),
    this.bookId = const Value.absent(),
    this.audioPrint = const Value.absent(),
    this.done = const Value.absent(),
    this.starts = const Value.absent(),
    this.leftOut = const Value.absent(),
    this.version = const Value.absent(),
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  AudioTextMapsCompanion.insert({
    required String partId,
    required String bookId,
    required String audioPrint,
    this.done = const Value.absent(),
    this.starts = const Value.absent(),
    this.leftOut = const Value.absent(),
    this.version = const Value.absent(),
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  }) : partId = Value(partId),
       bookId = Value(bookId),
       audioPrint = Value(audioPrint);
  static Insertable<AudioTextMapRow> custom({
    Expression<String>? partId,
    Expression<String>? bookId,
    Expression<String>? audioPrint,
    Expression<bool>? done,
    Expression<int>? starts,
    Expression<bool>? leftOut,
    Expression<int>? version,
    Expression<Uint8List>? body,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (partId != null) 'part_id': partId,
      if (bookId != null) 'book_id': bookId,
      if (audioPrint != null) 'audio_print': audioPrint,
      if (done != null) 'done': done,
      if (starts != null) 'starts': starts,
      if (leftOut != null) 'left_out': leftOut,
      if (version != null) 'version': version,
      if (body != null) 'body': body,
      if (rowid != null) 'rowid': rowid,
    });
  }

  AudioTextMapsCompanion copyWith({
    Value<String>? partId,
    Value<String>? bookId,
    Value<String>? audioPrint,
    Value<bool>? done,
    Value<int>? starts,
    Value<bool>? leftOut,
    Value<int?>? version,
    Value<Uint8List?>? body,
    Value<int>? rowid,
  }) {
    return AudioTextMapsCompanion(
      partId: partId ?? this.partId,
      bookId: bookId ?? this.bookId,
      audioPrint: audioPrint ?? this.audioPrint,
      done: done ?? this.done,
      starts: starts ?? this.starts,
      leftOut: leftOut ?? this.leftOut,
      version: version ?? this.version,
      body: body ?? this.body,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (partId.present) {
      map['part_id'] = Variable<String>(partId.value);
    }
    if (bookId.present) {
      map['book_id'] = Variable<String>(bookId.value);
    }
    if (audioPrint.present) {
      map['audio_print'] = Variable<String>(audioPrint.value);
    }
    if (done.present) {
      map['done'] = Variable<bool>(done.value);
    }
    if (starts.present) {
      map['starts'] = Variable<int>(starts.value);
    }
    if (leftOut.present) {
      map['left_out'] = Variable<bool>(leftOut.value);
    }
    if (version.present) {
      map['version'] = Variable<int>(version.value);
    }
    if (body.present) {
      map['body'] = Variable<Uint8List>(body.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('AudioTextMapsCompanion(')
          ..write('partId: $partId, ')
          ..write('bookId: $bookId, ')
          ..write('audioPrint: $audioPrint, ')
          ..write('done: $done, ')
          ..write('starts: $starts, ')
          ..write('leftOut: $leftOut, ')
          ..write('version: $version, ')
          ..write('body: $body, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

class $HeardPieceRowsTable extends HeardPieceRows
    with TableInfo<$HeardPieceRowsTable, HeardPieceRow> {
  @override
  final GeneratedDatabase attachedDatabase;
  final String? _alias;
  $HeardPieceRowsTable(this.attachedDatabase, [this._alias]);
  static const VerificationMeta _partIdMeta = const VerificationMeta('partId');
  @override
  late final GeneratedColumn<String> partId = GeneratedColumn<String>(
    'part_id',
    aliasedName,
    false,
    type: DriftSqlType.string,
    requiredDuringInsert: true,
    defaultConstraints: GeneratedColumn.constraintIsAlways(
      'REFERENCES audio_text_maps (part_id) ON DELETE CASCADE',
    ),
  );
  static const VerificationMeta _fromMsMeta = const VerificationMeta('fromMs');
  @override
  late final GeneratedColumn<int> fromMs = GeneratedColumn<int>(
    'from_ms',
    aliasedName,
    false,
    check: () => const CustomExpression<bool>('"from_ms" >= 0'),
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _toMsMeta = const VerificationMeta('toMs');
  @override
  late final GeneratedColumn<int> toMs = GeneratedColumn<int>(
    'to_ms',
    aliasedName,
    false,
    type: DriftSqlType.int,
    requiredDuringInsert: true,
  );
  static const VerificationMeta _bodyMeta = const VerificationMeta('body');
  @override
  late final GeneratedColumn<Uint8List> body = GeneratedColumn<Uint8List>(
    'body',
    aliasedName,
    false,
    type: DriftSqlType.blob,
    requiredDuringInsert: true,
  );
  @override
  List<GeneratedColumn> get $columns => [partId, fromMs, toMs, body];
  @override
  String get aliasedName => _alias ?? actualTableName;
  @override
  String get actualTableName => $name;
  static const String $name = 'heard_pieces';
  @override
  VerificationContext validateIntegrity(
    Insertable<HeardPieceRow> instance, {
    bool isInserting = false,
  }) {
    final context = VerificationContext();
    final data = instance.toColumns(true);
    if (data.containsKey('part_id')) {
      context.handle(
        _partIdMeta,
        partId.isAcceptableOrUnknown(data['part_id']!, _partIdMeta),
      );
    } else if (isInserting) {
      context.missing(_partIdMeta);
    }
    if (data.containsKey('from_ms')) {
      context.handle(
        _fromMsMeta,
        fromMs.isAcceptableOrUnknown(data['from_ms']!, _fromMsMeta),
      );
    } else if (isInserting) {
      context.missing(_fromMsMeta);
    }
    if (data.containsKey('to_ms')) {
      context.handle(
        _toMsMeta,
        toMs.isAcceptableOrUnknown(data['to_ms']!, _toMsMeta),
      );
    } else if (isInserting) {
      context.missing(_toMsMeta);
    }
    if (data.containsKey('body')) {
      context.handle(
        _bodyMeta,
        body.isAcceptableOrUnknown(data['body']!, _bodyMeta),
      );
    } else if (isInserting) {
      context.missing(_bodyMeta);
    }
    return context;
  }

  @override
  Set<GeneratedColumn> get $primaryKey => {partId, fromMs};
  @override
  HeardPieceRow map(Map<String, dynamic> data, {String? tablePrefix}) {
    final effectivePrefix = tablePrefix != null ? '$tablePrefix.' : '';
    return HeardPieceRow(
      partId: attachedDatabase.typeMapping.read(
        DriftSqlType.string,
        data['${effectivePrefix}part_id'],
      )!,
      fromMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}from_ms'],
      )!,
      toMs: attachedDatabase.typeMapping.read(
        DriftSqlType.int,
        data['${effectivePrefix}to_ms'],
      )!,
      body: attachedDatabase.typeMapping.read(
        DriftSqlType.blob,
        data['${effectivePrefix}body'],
      )!,
    );
  }

  @override
  $HeardPieceRowsTable createAlias(String alias) {
    return $HeardPieceRowsTable(attachedDatabase, alias);
  }
}

class HeardPieceRow extends DataClass implements Insertable<HeardPieceRow> {
  /// The audio file.
  final String partId;

  /// Where the piece starts in the file.
  final int fromMs;

  /// Where it ends.
  final int toMs;

  /// The words with their times, as `encodeHeardPiece` writes them.
  final Uint8List body;
  const HeardPieceRow({
    required this.partId,
    required this.fromMs,
    required this.toMs,
    required this.body,
  });
  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    map['part_id'] = Variable<String>(partId);
    map['from_ms'] = Variable<int>(fromMs);
    map['to_ms'] = Variable<int>(toMs);
    map['body'] = Variable<Uint8List>(body);
    return map;
  }

  HeardPieceRowsCompanion toCompanion(bool nullToAbsent) {
    return HeardPieceRowsCompanion(
      partId: Value(partId),
      fromMs: Value(fromMs),
      toMs: Value(toMs),
      body: Value(body),
    );
  }

  factory HeardPieceRow.fromJson(
    Map<String, dynamic> json, {
    ValueSerializer? serializer,
  }) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return HeardPieceRow(
      partId: serializer.fromJson<String>(json['partId']),
      fromMs: serializer.fromJson<int>(json['fromMs']),
      toMs: serializer.fromJson<int>(json['toMs']),
      body: serializer.fromJson<Uint8List>(json['body']),
    );
  }
  @override
  Map<String, dynamic> toJson({ValueSerializer? serializer}) {
    serializer ??= driftRuntimeOptions.defaultSerializer;
    return <String, dynamic>{
      'partId': serializer.toJson<String>(partId),
      'fromMs': serializer.toJson<int>(fromMs),
      'toMs': serializer.toJson<int>(toMs),
      'body': serializer.toJson<Uint8List>(body),
    };
  }

  HeardPieceRow copyWith({
    String? partId,
    int? fromMs,
    int? toMs,
    Uint8List? body,
  }) => HeardPieceRow(
    partId: partId ?? this.partId,
    fromMs: fromMs ?? this.fromMs,
    toMs: toMs ?? this.toMs,
    body: body ?? this.body,
  );
  HeardPieceRow copyWithCompanion(HeardPieceRowsCompanion data) {
    return HeardPieceRow(
      partId: data.partId.present ? data.partId.value : this.partId,
      fromMs: data.fromMs.present ? data.fromMs.value : this.fromMs,
      toMs: data.toMs.present ? data.toMs.value : this.toMs,
      body: data.body.present ? data.body.value : this.body,
    );
  }

  @override
  String toString() {
    return (StringBuffer('HeardPieceRow(')
          ..write('partId: $partId, ')
          ..write('fromMs: $fromMs, ')
          ..write('toMs: $toMs, ')
          ..write('body: $body')
          ..write(')'))
        .toString();
  }

  @override
  int get hashCode =>
      Object.hash(partId, fromMs, toMs, $driftBlobEquality.hash(body));
  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HeardPieceRow &&
          other.partId == this.partId &&
          other.fromMs == this.fromMs &&
          other.toMs == this.toMs &&
          $driftBlobEquality.equals(other.body, this.body));
}

class HeardPieceRowsCompanion extends UpdateCompanion<HeardPieceRow> {
  final Value<String> partId;
  final Value<int> fromMs;
  final Value<int> toMs;
  final Value<Uint8List> body;
  final Value<int> rowid;
  const HeardPieceRowsCompanion({
    this.partId = const Value.absent(),
    this.fromMs = const Value.absent(),
    this.toMs = const Value.absent(),
    this.body = const Value.absent(),
    this.rowid = const Value.absent(),
  });
  HeardPieceRowsCompanion.insert({
    required String partId,
    required int fromMs,
    required int toMs,
    required Uint8List body,
    this.rowid = const Value.absent(),
  }) : partId = Value(partId),
       fromMs = Value(fromMs),
       toMs = Value(toMs),
       body = Value(body);
  static Insertable<HeardPieceRow> custom({
    Expression<String>? partId,
    Expression<int>? fromMs,
    Expression<int>? toMs,
    Expression<Uint8List>? body,
    Expression<int>? rowid,
  }) {
    return RawValuesInsertable({
      if (partId != null) 'part_id': partId,
      if (fromMs != null) 'from_ms': fromMs,
      if (toMs != null) 'to_ms': toMs,
      if (body != null) 'body': body,
      if (rowid != null) 'rowid': rowid,
    });
  }

  HeardPieceRowsCompanion copyWith({
    Value<String>? partId,
    Value<int>? fromMs,
    Value<int>? toMs,
    Value<Uint8List>? body,
    Value<int>? rowid,
  }) {
    return HeardPieceRowsCompanion(
      partId: partId ?? this.partId,
      fromMs: fromMs ?? this.fromMs,
      toMs: toMs ?? this.toMs,
      body: body ?? this.body,
      rowid: rowid ?? this.rowid,
    );
  }

  @override
  Map<String, Expression> toColumns(bool nullToAbsent) {
    final map = <String, Expression>{};
    if (partId.present) {
      map['part_id'] = Variable<String>(partId.value);
    }
    if (fromMs.present) {
      map['from_ms'] = Variable<int>(fromMs.value);
    }
    if (toMs.present) {
      map['to_ms'] = Variable<int>(toMs.value);
    }
    if (body.present) {
      map['body'] = Variable<Uint8List>(body.value);
    }
    if (rowid.present) {
      map['rowid'] = Variable<int>(rowid.value);
    }
    return map;
  }

  @override
  String toString() {
    return (StringBuffer('HeardPieceRowsCompanion(')
          ..write('partId: $partId, ')
          ..write('fromMs: $fromMs, ')
          ..write('toMs: $toMs, ')
          ..write('body: $body, ')
          ..write('rowid: $rowid')
          ..write(')'))
        .toString();
  }
}

abstract class _$LibraryDatabase extends GeneratedDatabase {
  _$LibraryDatabase(QueryExecutor e) : super(e);
  $LibraryDatabaseManager get managers => $LibraryDatabaseManager(this);
  late final $ItemsTable items = $ItemsTable(this);
  late final $BookPartsTable bookParts = $BookPartsTable(this);
  late final $LinkedGrantsTable linkedGrants = $LinkedGrantsTable(this);
  late final $ChaptersTable chapters = $ChaptersTable(this);
  late final $ProgressTable progress = $ProgressTable(this);
  late final $SettingsTable settings = $SettingsTable(this);
  late final $AcquisitionAttemptsTable acquisitionAttempts =
      $AcquisitionAttemptsTable(this);
  late final $CompanionTextsTable companionTexts = $CompanionTextsTable(this);
  late final $TextChapterMatchesTable textChapterMatches =
      $TextChapterMatchesTable(this);
  late final $TextReadingPositionsTable textReadingPositions =
      $TextReadingPositionsTable(this);
  late final $TextCorrectionPointsTable textCorrectionPoints =
      $TextCorrectionPointsTable(this);
  late final $TextHeardPointsTable textHeardPoints = $TextHeardPointsTable(
    this,
  );
  late final $RecentSearchesTable recentSearches = $RecentSearchesTable(this);
  late final $DownloadsTable downloads = $DownloadsTable(this);
  late final $DownloadFilesTable downloadFiles = $DownloadFilesTable(this);
  late final $PlayQueueEntriesTable playQueueEntries = $PlayQueueEntriesTable(
    this,
  );
  late final $BookDetailRowsTable bookDetailRows = $BookDetailRowsTable(this);
  late final $PlayedStretchesTable playedStretches = $PlayedStretchesTable(
    this,
  );
  late final $HeardBeforeAnswersTable heardBeforeAnswers =
      $HeardBeforeAnswersTable(this);
  late final $BookSummariesTable bookSummaries = $BookSummariesTable(this);
  late final $ChapterNameRowsTable chapterNameRows = $ChapterNameRowsTable(
    this,
  );
  late final $JoinedNameRowsTable joinedNameRows = $JoinedNameRowsTable(this);
  late final $AudioTextMapBooksTable audioTextMapBooks =
      $AudioTextMapBooksTable(this);
  late final $AudioTextMapsTable audioTextMaps = $AudioTextMapsTable(this);
  late final $HeardPieceRowsTable heardPieceRows = $HeardPieceRowsTable(this);
  late final Index itemsParentOrder = Index(
    'items_parent_order',
    'CREATE INDEX items_parent_order ON items (parent_id, sort_order)',
  );
  late final Index itemsTitleNormalized = Index(
    'items_title_normalized',
    'CREATE INDEX items_title_normalized ON items (title_normalized)',
  );
  late final Index itemsContentHash = Index(
    'items_content_hash',
    'CREATE INDEX items_content_hash ON items (content_hash)',
  );
  late final Index itemsAddedAt = Index(
    'items_added_at',
    'CREATE INDEX items_added_at ON items (added_at)',
  );
  late final Index bookPartsBookOrder = Index(
    'book_parts_book_order',
    'CREATE INDEX book_parts_book_order ON book_parts (book_id, part_index)',
  );
  late final Index chaptersBookOrder = Index(
    'chapters_book_order',
    'CREATE INDEX chapters_book_order ON chapters (book_id, chapter_index)',
  );
  late final Index progressLastPlayed = Index(
    'progress_last_played',
    'CREATE INDEX progress_last_played ON progress (last_played_at)',
  );
  late final Index acquisitionAttemptsStarted = Index(
    'acquisition_attempts_started',
    'CREATE INDEX acquisition_attempts_started ON acquisition_attempts (started_at)',
  );
  late final Index acquisitionAttemptsPluginStarted = Index(
    'acquisition_attempts_plugin_started',
    'CREATE INDEX acquisition_attempts_plugin_started ON acquisition_attempts (plugin_id, started_at)',
  );
  late final Index textCorrectionPointsChapter = Index(
    'text_correction_points_chapter',
    'CREATE INDEX text_correction_points_chapter ON text_correction_points (book_id, audio_chapter_id)',
  );
  late final Index recentSearchesLastUsed = Index(
    'recent_searches_last_used',
    'CREATE INDEX recent_searches_last_used ON recent_searches (last_used)',
  );
  late final Index downloadsQueueOrder = Index(
    'downloads_queue_order',
    'CREATE INDEX downloads_queue_order ON downloads (queue_order)',
  );
  late final Index downloadsPluginItem = Index(
    'downloads_plugin_item',
    'CREATE INDEX downloads_plugin_item ON downloads (plugin_id, item_id)',
  );
  @override
  Iterable<TableInfo<Table, Object?>> get allTables =>
      allSchemaEntities.whereType<TableInfo<Table, Object?>>();
  @override
  List<DatabaseSchemaEntity> get allSchemaEntities => [
    items,
    bookParts,
    linkedGrants,
    chapters,
    progress,
    settings,
    acquisitionAttempts,
    companionTexts,
    textChapterMatches,
    textReadingPositions,
    textCorrectionPoints,
    textHeardPoints,
    recentSearches,
    downloads,
    downloadFiles,
    playQueueEntries,
    bookDetailRows,
    playedStretches,
    heardBeforeAnswers,
    bookSummaries,
    chapterNameRows,
    joinedNameRows,
    audioTextMapBooks,
    audioTextMaps,
    heardPieceRows,
    itemsParentOrder,
    itemsTitleNormalized,
    itemsContentHash,
    itemsAddedAt,
    bookPartsBookOrder,
    chaptersBookOrder,
    progressLastPlayed,
    acquisitionAttemptsStarted,
    acquisitionAttemptsPluginStarted,
    textCorrectionPointsChapter,
    recentSearchesLastUsed,
    downloadsQueueOrder,
    downloadsPluginItem,
  ];
  @override
  StreamQueryUpdateRules get streamUpdateRules => const StreamQueryUpdateRules([
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('items', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('book_parts', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('chapters', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('progress', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('companion_texts', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('text_chapter_matches', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('text_reading_positions', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('text_correction_points', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('text_heard_points', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('downloads', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'downloads',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('download_files', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('play_queue', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('book_details', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('played_stretches', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('heard_before_answers', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('book_summaries', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('chapter_names', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('joined_names', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'items',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('audio_text_map_books', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'companion_texts',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('audio_text_map_books', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'companion_texts',
        limitUpdateKind: UpdateKind.update,
      ),
      result: [TableUpdate('audio_text_map_books', kind: UpdateKind.update)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'book_parts',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('audio_text_maps', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'audio_text_map_books',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('audio_text_maps', kind: UpdateKind.delete)],
    ),
    WritePropagation(
      on: TableUpdateQuery.onTableName(
        'audio_text_maps',
        limitUpdateKind: UpdateKind.delete,
      ),
      result: [TableUpdate('heard_pieces', kind: UpdateKind.delete)],
    ),
  ]);
}

typedef $$ItemsTableCreateCompanionBuilder = ItemsCompanion Function({
  required String id,
  required ItemKind kind,
  Value<String?> parentId,
  Value<int> sortOrder,
  required String title,
  Value<String> titleNormalized,
  Value<String?> author,
  Value<String?> coverPath,
  Value<String?> sourceId,
  Value<String?> sourceUrl,
  Value<String?> contentHash,
  required DateTime addedAt,
  Value<String> authorNormalized,
  Value<int> rowid,
});
typedef $$ItemsTableUpdateCompanionBuilder = ItemsCompanion Function({
  Value<String> id,
  Value<ItemKind> kind,
  Value<String?> parentId,
  Value<int> sortOrder,
  Value<String> title,
  Value<String> titleNormalized,
  Value<String?> author,
  Value<String?> coverPath,
  Value<String?> sourceId,
  Value<String?> sourceUrl,
  Value<String?> contentHash,
  Value<DateTime> addedAt,
  Value<String> authorNormalized,
  Value<int> rowid,
});

final class $$ItemsTableReferences
    extends BaseReferences<_$LibraryDatabase, $ItemsTable, Item> {
  $$ItemsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _parentIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('items__parent_id__items__id');

  $$ItemsTableProcessedTableManager? get parentId {
    final $_column = $_itemColumn<String>('parent_id');
    if ($_column == null) return null;
    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_parentIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$BookPartsTable, List<BookPart>>
  _bookPartsRefsTable(_$LibraryDatabase db) => MultiTypedResultKey.fromTable(
    db.bookParts,
    aliasName: 'items__id__book_parts__book_id',
  );

  $$BookPartsTableProcessedTableManager get bookPartsRefs {
    final manager = $$BookPartsTableTableManager(
      $_db,
      $_db.bookParts,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_bookPartsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ChaptersTable, List<Chapter>> _chaptersRefsTable(
    _$LibraryDatabase db,
  ) => MultiTypedResultKey.fromTable(
    db.chapters,
    aliasName: 'items__id__chapters__book_id',
  );

  $$ChaptersTableProcessedTableManager get chaptersRefs {
    final manager = $$ChaptersTableTableManager(
      $_db,
      $_db.chapters,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_chaptersRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ProgressTable, List<ProgressData>>
  _progressRefsTable(_$LibraryDatabase db) => MultiTypedResultKey.fromTable(
    db.progress,
    aliasName: 'items__id__progress__book_id',
  );

  $$ProgressTableProcessedTableManager get progressRefs {
    final manager = $$ProgressTableTableManager(
      $_db,
      $_db.progress,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_progressRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$CompanionTextsTable, List<CompanionTextRow>>
  _companionTextsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.companionTexts,
        aliasName: 'items__id__companion_texts__book_id',
      );

  $$CompanionTextsTableProcessedTableManager get companionTextsRefs {
    final manager = $$CompanionTextsTableTableManager(
      $_db,
      $_db.companionTexts,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_companionTextsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $TextChapterMatchesTable,
    List<TextChapterMatchRow>
  >
  _textChapterMatchesRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.textChapterMatches,
        aliasName: 'items__id__text_chapter_matches__book_id',
      );

  $$TextChapterMatchesTableProcessedTableManager get textChapterMatchesRefs {
    final manager = $$TextChapterMatchesTableTableManager(
      $_db,
      $_db.textChapterMatches,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _textChapterMatchesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $TextReadingPositionsTable,
    List<TextReadingPositionRow>
  >
  _textReadingPositionsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.textReadingPositions,
        aliasName: 'items__id__text_reading_positions__book_id',
      );

  $$TextReadingPositionsTableProcessedTableManager
  get textReadingPositionsRefs {
    final manager = $$TextReadingPositionsTableTableManager(
      $_db,
      $_db.textReadingPositions,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _textReadingPositionsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $TextCorrectionPointsTable,
    List<TextCorrectionPointRow>
  >
  _textCorrectionPointsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.textCorrectionPoints,
        aliasName: 'items__id__text_correction_points__book_id',
      );

  $$TextCorrectionPointsTableProcessedTableManager
  get textCorrectionPointsRefs {
    final manager = $$TextCorrectionPointsTableTableManager(
      $_db,
      $_db.textCorrectionPoints,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _textCorrectionPointsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$TextHeardPointsTable, List<TextHeardPointRow>>
  _textHeardPointsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.textHeardPoints,
        aliasName: 'items__id__text_heard_points__book_id',
      );

  $$TextHeardPointsTableProcessedTableManager get textHeardPointsRefs {
    final manager = $$TextHeardPointsTableTableManager(
      $_db,
      $_db.textHeardPoints,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _textHeardPointsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$DownloadsTable, List<DownloadRow>>
  _downloadsRefsTable(_$LibraryDatabase db) => MultiTypedResultKey.fromTable(
    db.downloads,
    aliasName: 'items__id__downloads__target_book_id',
  );

  $$DownloadsTableProcessedTableManager get downloadsRefs {
    final manager = $$DownloadsTableTableManager(
      $_db,
      $_db.downloads,
    ).filter((f) => f.targetBookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_downloadsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PlayQueueEntriesTable, List<PlayQueueRow>>
  _playQueueEntriesRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.playQueueEntries,
        aliasName: 'items__id__play_queue__book_id',
      );

  $$PlayQueueEntriesTableProcessedTableManager get playQueueEntriesRefs {
    final manager = $$PlayQueueEntriesTableTableManager(
      $_db,
      $_db.playQueueEntries,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _playQueueEntriesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$BookDetailRowsTable, List<BookDetailRow>>
  _bookDetailRowsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.bookDetailRows,
        aliasName: 'items__id__book_details__book_id',
      );

  $$BookDetailRowsTableProcessedTableManager get bookDetailRowsRefs {
    final manager = $$BookDetailRowsTableTableManager(
      $_db,
      $_db.bookDetailRows,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_bookDetailRowsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$PlayedStretchesTable, List<PlayedStretchRow>>
  _playedStretchesRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.playedStretches,
        aliasName: 'items__id__played_stretches__book_id',
      );

  $$PlayedStretchesTableProcessedTableManager get playedStretchesRefs {
    final manager = $$PlayedStretchesTableTableManager(
      $_db,
      $_db.playedStretches,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _playedStretchesRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<
    $HeardBeforeAnswersTable,
    List<HeardBeforeAnswerRow>
  >
  _heardBeforeAnswersRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.heardBeforeAnswers,
        aliasName: 'items__id__heard_before_answers__book_id',
      );

  $$HeardBeforeAnswersTableProcessedTableManager get heardBeforeAnswersRefs {
    final manager = $$HeardBeforeAnswersTableTableManager(
      $_db,
      $_db.heardBeforeAnswers,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _heardBeforeAnswersRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$BookSummariesTable, List<BookSummaryRow>>
  _bookSummariesRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.bookSummaries,
        aliasName: 'items__id__book_summaries__book_id',
      );

  $$BookSummariesTableProcessedTableManager get bookSummariesRefs {
    final manager = $$BookSummariesTableTableManager(
      $_db,
      $_db.bookSummaries,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_bookSummariesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$ChapterNameRowsTable, List<ChapterNamesRow>>
  _chapterNameRowsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.chapterNameRows,
        aliasName: 'items__id__chapter_names__book_id',
      );

  $$ChapterNameRowsTableProcessedTableManager get chapterNameRowsRefs {
    final manager = $$ChapterNameRowsTableTableManager(
      $_db,
      $_db.chapterNameRows,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _chapterNameRowsRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$JoinedNameRowsTable, List<JoinedNamesRow>>
  _joinedNameRowsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.joinedNameRows,
        aliasName: 'items__id__joined_names__book_id',
      );

  $$JoinedNameRowsTableProcessedTableManager get joinedNameRowsRefs {
    final manager = $$JoinedNameRowsTableTableManager(
      $_db,
      $_db.joinedNameRows,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_joinedNameRowsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }

  static MultiTypedResultKey<$AudioTextMapBooksTable, List<AudioTextMapBookRow>>
  _audioTextMapBooksRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.audioTextMapBooks,
        aliasName: 'items__id__audio_text_map_books__book_id',
      );

  $$AudioTextMapBooksTableProcessedTableManager get audioTextMapBooksRefs {
    final manager = $$AudioTextMapBooksTableTableManager(
      $_db,
      $_db.audioTextMapBooks,
    ).filter((f) => f.bookId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _audioTextMapBooksRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$ItemsTableFilterComposer
    extends Composer<_$LibraryDatabase, $ItemsTable> {
  $$ItemsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<ItemKind, ItemKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get titleNormalized => $composableBuilder(
    column: $table.titleNormalized,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authorNormalized => $composableBuilder(
    column: $table.authorNormalized,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get parentId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> bookPartsRefs(
    Expression<bool> Function($$BookPartsTableFilterComposer f) f,
  ) {
    final $$BookPartsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableFilterComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> chaptersRefs(
    Expression<bool> Function($$ChaptersTableFilterComposer f) f,
  ) {
    final $$ChaptersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableFilterComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> progressRefs(
    Expression<bool> Function($$ProgressTableFilterComposer f) f,
  ) {
    final $$ProgressTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.progress,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProgressTableFilterComposer(
            $db: $db,
            $table: $db.progress,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> companionTextsRefs(
    Expression<bool> Function($$CompanionTextsTableFilterComposer f) f,
  ) {
    final $$CompanionTextsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.companionTexts,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CompanionTextsTableFilterComposer(
            $db: $db,
            $table: $db.companionTexts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> textChapterMatchesRefs(
    Expression<bool> Function($$TextChapterMatchesTableFilterComposer f) f,
  ) {
    final $$TextChapterMatchesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.textChapterMatches,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TextChapterMatchesTableFilterComposer(
            $db: $db,
            $table: $db.textChapterMatches,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> textReadingPositionsRefs(
    Expression<bool> Function($$TextReadingPositionsTableFilterComposer f) f,
  ) {
    final $$TextReadingPositionsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.textReadingPositions,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TextReadingPositionsTableFilterComposer(
            $db: $db,
            $table: $db.textReadingPositions,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> textCorrectionPointsRefs(
    Expression<bool> Function($$TextCorrectionPointsTableFilterComposer f) f,
  ) {
    final $$TextCorrectionPointsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.textCorrectionPoints,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TextCorrectionPointsTableFilterComposer(
            $db: $db,
            $table: $db.textCorrectionPoints,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> textHeardPointsRefs(
    Expression<bool> Function($$TextHeardPointsTableFilterComposer f) f,
  ) {
    final $$TextHeardPointsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.textHeardPoints,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TextHeardPointsTableFilterComposer(
            $db: $db,
            $table: $db.textHeardPoints,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> downloadsRefs(
    Expression<bool> Function($$DownloadsTableFilterComposer f) f,
  ) {
    final $$DownloadsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.downloads,
      getReferencedColumn: (t) => t.targetBookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadsTableFilterComposer(
            $db: $db,
            $table: $db.downloads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> playQueueEntriesRefs(
    Expression<bool> Function($$PlayQueueEntriesTableFilterComposer f) f,
  ) {
    final $$PlayQueueEntriesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.playQueueEntries,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PlayQueueEntriesTableFilterComposer(
            $db: $db,
            $table: $db.playQueueEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> bookDetailRowsRefs(
    Expression<bool> Function($$BookDetailRowsTableFilterComposer f) f,
  ) {
    final $$BookDetailRowsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookDetailRows,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookDetailRowsTableFilterComposer(
            $db: $db,
            $table: $db.bookDetailRows,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> playedStretchesRefs(
    Expression<bool> Function($$PlayedStretchesTableFilterComposer f) f,
  ) {
    final $$PlayedStretchesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.playedStretches,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PlayedStretchesTableFilterComposer(
            $db: $db,
            $table: $db.playedStretches,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> heardBeforeAnswersRefs(
    Expression<bool> Function($$HeardBeforeAnswersTableFilterComposer f) f,
  ) {
    final $$HeardBeforeAnswersTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.heardBeforeAnswers,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$HeardBeforeAnswersTableFilterComposer(
            $db: $db,
            $table: $db.heardBeforeAnswers,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> bookSummariesRefs(
    Expression<bool> Function($$BookSummariesTableFilterComposer f) f,
  ) {
    final $$BookSummariesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookSummaries,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookSummariesTableFilterComposer(
            $db: $db,
            $table: $db.bookSummaries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> chapterNameRowsRefs(
    Expression<bool> Function($$ChapterNameRowsTableFilterComposer f) f,
  ) {
    final $$ChapterNameRowsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapterNameRows,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChapterNameRowsTableFilterComposer(
            $db: $db,
            $table: $db.chapterNameRows,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> joinedNameRowsRefs(
    Expression<bool> Function($$JoinedNameRowsTableFilterComposer f) f,
  ) {
    final $$JoinedNameRowsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.joinedNameRows,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$JoinedNameRowsTableFilterComposer(
            $db: $db,
            $table: $db.joinedNameRows,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<bool> audioTextMapBooksRefs(
    Expression<bool> Function($$AudioTextMapBooksTableFilterComposer f) f,
  ) {
    final $$AudioTextMapBooksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.audioTextMapBooks,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AudioTextMapBooksTableFilterComposer(
            $db: $db,
            $table: $db.audioTextMapBooks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$ItemsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ItemsTable> {
  $$ItemsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sortOrder => $composableBuilder(
    column: $table.sortOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get titleNormalized => $composableBuilder(
    column: $table.titleNormalized,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get coverPath => $composableBuilder(
    column: $table.coverPath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceUrl => $composableBuilder(
    column: $table.sourceUrl,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get addedAt => $composableBuilder(
    column: $table.addedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authorNormalized => $composableBuilder(
    column: $table.authorNormalized,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get parentId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ItemsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ItemsTable> {
  $$ItemsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<ItemKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get sortOrder =>
      $composableBuilder(column: $table.sortOrder, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get titleNormalized => $composableBuilder(
    column: $table.titleNormalized,
    builder: (column) => column,
  );

  GeneratedColumn<String> get author =>
      $composableBuilder(column: $table.author, builder: (column) => column);

  GeneratedColumn<String> get coverPath =>
      $composableBuilder(column: $table.coverPath, builder: (column) => column);

  GeneratedColumn<String> get sourceId =>
      $composableBuilder(column: $table.sourceId, builder: (column) => column);

  GeneratedColumn<String> get sourceUrl =>
      $composableBuilder(column: $table.sourceUrl, builder: (column) => column);

  GeneratedColumn<String> get contentHash => $composableBuilder(
    column: $table.contentHash,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get addedAt =>
      $composableBuilder(column: $table.addedAt, builder: (column) => column);

  GeneratedColumn<String> get authorNormalized => $composableBuilder(
    column: $table.authorNormalized,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get parentId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.parentId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> bookPartsRefs<T extends Object>(
    Expression<T> Function($$BookPartsTableAnnotationComposer a) f,
  ) {
    final $$BookPartsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableAnnotationComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> chaptersRefs<T extends Object>(
    Expression<T> Function($$ChaptersTableAnnotationComposer a) f,
  ) {
    final $$ChaptersTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapters,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChaptersTableAnnotationComposer(
            $db: $db,
            $table: $db.chapters,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> progressRefs<T extends Object>(
    Expression<T> Function($$ProgressTableAnnotationComposer a) f,
  ) {
    final $$ProgressTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.progress,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ProgressTableAnnotationComposer(
            $db: $db,
            $table: $db.progress,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> companionTextsRefs<T extends Object>(
    Expression<T> Function($$CompanionTextsTableAnnotationComposer a) f,
  ) {
    final $$CompanionTextsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.companionTexts,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CompanionTextsTableAnnotationComposer(
            $db: $db,
            $table: $db.companionTexts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> textChapterMatchesRefs<T extends Object>(
    Expression<T> Function($$TextChapterMatchesTableAnnotationComposer a) f,
  ) {
    final $$TextChapterMatchesTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.textChapterMatches,
          getReferencedColumn: (t) => t.bookId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$TextChapterMatchesTableAnnotationComposer(
                $db: $db,
                $table: $db.textChapterMatches,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> textReadingPositionsRefs<T extends Object>(
    Expression<T> Function($$TextReadingPositionsTableAnnotationComposer a) f,
  ) {
    final $$TextReadingPositionsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.textReadingPositions,
          getReferencedColumn: (t) => t.bookId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$TextReadingPositionsTableAnnotationComposer(
                $db: $db,
                $table: $db.textReadingPositions,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> textCorrectionPointsRefs<T extends Object>(
    Expression<T> Function($$TextCorrectionPointsTableAnnotationComposer a) f,
  ) {
    final $$TextCorrectionPointsTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.textCorrectionPoints,
          getReferencedColumn: (t) => t.bookId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$TextCorrectionPointsTableAnnotationComposer(
                $db: $db,
                $table: $db.textCorrectionPoints,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> textHeardPointsRefs<T extends Object>(
    Expression<T> Function($$TextHeardPointsTableAnnotationComposer a) f,
  ) {
    final $$TextHeardPointsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.textHeardPoints,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$TextHeardPointsTableAnnotationComposer(
            $db: $db,
            $table: $db.textHeardPoints,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> downloadsRefs<T extends Object>(
    Expression<T> Function($$DownloadsTableAnnotationComposer a) f,
  ) {
    final $$DownloadsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.downloads,
      getReferencedColumn: (t) => t.targetBookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadsTableAnnotationComposer(
            $db: $db,
            $table: $db.downloads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> playQueueEntriesRefs<T extends Object>(
    Expression<T> Function($$PlayQueueEntriesTableAnnotationComposer a) f,
  ) {
    final $$PlayQueueEntriesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.playQueueEntries,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PlayQueueEntriesTableAnnotationComposer(
            $db: $db,
            $table: $db.playQueueEntries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> bookDetailRowsRefs<T extends Object>(
    Expression<T> Function($$BookDetailRowsTableAnnotationComposer a) f,
  ) {
    final $$BookDetailRowsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookDetailRows,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookDetailRowsTableAnnotationComposer(
            $db: $db,
            $table: $db.bookDetailRows,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> playedStretchesRefs<T extends Object>(
    Expression<T> Function($$PlayedStretchesTableAnnotationComposer a) f,
  ) {
    final $$PlayedStretchesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.playedStretches,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$PlayedStretchesTableAnnotationComposer(
            $db: $db,
            $table: $db.playedStretches,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> heardBeforeAnswersRefs<T extends Object>(
    Expression<T> Function($$HeardBeforeAnswersTableAnnotationComposer a) f,
  ) {
    final $$HeardBeforeAnswersTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.heardBeforeAnswers,
          getReferencedColumn: (t) => t.bookId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$HeardBeforeAnswersTableAnnotationComposer(
                $db: $db,
                $table: $db.heardBeforeAnswers,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }

  Expression<T> bookSummariesRefs<T extends Object>(
    Expression<T> Function($$BookSummariesTableAnnotationComposer a) f,
  ) {
    final $$BookSummariesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.bookSummaries,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookSummariesTableAnnotationComposer(
            $db: $db,
            $table: $db.bookSummaries,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> chapterNameRowsRefs<T extends Object>(
    Expression<T> Function($$ChapterNameRowsTableAnnotationComposer a) f,
  ) {
    final $$ChapterNameRowsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.chapterNameRows,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ChapterNameRowsTableAnnotationComposer(
            $db: $db,
            $table: $db.chapterNameRows,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> joinedNameRowsRefs<T extends Object>(
    Expression<T> Function($$JoinedNameRowsTableAnnotationComposer a) f,
  ) {
    final $$JoinedNameRowsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.joinedNameRows,
      getReferencedColumn: (t) => t.bookId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$JoinedNameRowsTableAnnotationComposer(
            $db: $db,
            $table: $db.joinedNameRows,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }

  Expression<T> audioTextMapBooksRefs<T extends Object>(
    Expression<T> Function($$AudioTextMapBooksTableAnnotationComposer a) f,
  ) {
    final $$AudioTextMapBooksTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.audioTextMapBooks,
          getReferencedColumn: (t) => t.bookId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$AudioTextMapBooksTableAnnotationComposer(
                $db: $db,
                $table: $db.audioTextMapBooks,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$ItemsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ItemsTable,
          Item,
          $$ItemsTableFilterComposer,
          $$ItemsTableOrderingComposer,
          $$ItemsTableAnnotationComposer,
          $$ItemsTableCreateCompanionBuilder,
          $$ItemsTableUpdateCompanionBuilder,
          (Item, $$ItemsTableReferences),
          Item,
          PrefetchHooks Function({
            bool parentId,
            bool bookPartsRefs,
            bool chaptersRefs,
            bool progressRefs,
            bool companionTextsRefs,
            bool textChapterMatchesRefs,
            bool textReadingPositionsRefs,
            bool textCorrectionPointsRefs,
            bool textHeardPointsRefs,
            bool downloadsRefs,
            bool playQueueEntriesRefs,
            bool bookDetailRowsRefs,
            bool playedStretchesRefs,
            bool heardBeforeAnswersRefs,
            bool bookSummariesRefs,
            bool chapterNameRowsRefs,
            bool joinedNameRowsRefs,
            bool audioTextMapBooksRefs,
          })
        > {
  $$ItemsTableTableManager(_$LibraryDatabase db, $ItemsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ItemsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ItemsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ItemsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<ItemKind> kind = const Value.absent(),
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> titleNormalized = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<String?> sourceId = const Value.absent(),
                Value<String?> sourceUrl = const Value.absent(),
                Value<String?> contentHash = const Value.absent(),
                Value<DateTime> addedAt = const Value.absent(),
                Value<String> authorNormalized = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion(
                id: id,
                kind: kind,
                parentId: parentId,
                sortOrder: sortOrder,
                title: title,
                titleNormalized: titleNormalized,
                author: author,
                coverPath: coverPath,
                sourceId: sourceId,
                sourceUrl: sourceUrl,
                contentHash: contentHash,
                addedAt: addedAt,
                authorNormalized: authorNormalized,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required ItemKind kind,
                Value<String?> parentId = const Value.absent(),
                Value<int> sortOrder = const Value.absent(),
                required String title,
                Value<String> titleNormalized = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<String?> coverPath = const Value.absent(),
                Value<String?> sourceId = const Value.absent(),
                Value<String?> sourceUrl = const Value.absent(),
                Value<String?> contentHash = const Value.absent(),
                required DateTime addedAt,
                Value<String> authorNormalized = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ItemsCompanion.insert(
                id: id,
                kind: kind,
                parentId: parentId,
                sortOrder: sortOrder,
                title: title,
                titleNormalized: titleNormalized,
                author: author,
                coverPath: coverPath,
                sourceId: sourceId,
                sourceUrl: sourceUrl,
                contentHash: contentHash,
                addedAt: addedAt,
                authorNormalized: authorNormalized,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ItemsTable, Item>(table),
                  $$ItemsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({
                parentId = false,
                bookPartsRefs = false,
                chaptersRefs = false,
                progressRefs = false,
                companionTextsRefs = false,
                textChapterMatchesRefs = false,
                textReadingPositionsRefs = false,
                textCorrectionPointsRefs = false,
                textHeardPointsRefs = false,
                downloadsRefs = false,
                playQueueEntriesRefs = false,
                bookDetailRowsRefs = false,
                playedStretchesRefs = false,
                heardBeforeAnswersRefs = false,
                bookSummariesRefs = false,
                chapterNameRowsRefs = false,
                joinedNameRowsRefs = false,
                audioTextMapBooksRefs = false,
              }) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (bookPartsRefs) db.bookParts,
                    if (chaptersRefs) db.chapters,
                    if (progressRefs) db.progress,
                    if (companionTextsRefs) db.companionTexts,
                    if (textChapterMatchesRefs) db.textChapterMatches,
                    if (textReadingPositionsRefs) db.textReadingPositions,
                    if (textCorrectionPointsRefs) db.textCorrectionPoints,
                    if (textHeardPointsRefs) db.textHeardPoints,
                    if (downloadsRefs) db.downloads,
                    if (playQueueEntriesRefs) db.playQueueEntries,
                    if (bookDetailRowsRefs) db.bookDetailRows,
                    if (playedStretchesRefs) db.playedStretches,
                    if (heardBeforeAnswersRefs) db.heardBeforeAnswers,
                    if (bookSummariesRefs) db.bookSummaries,
                    if (chapterNameRowsRefs) db.chapterNameRows,
                    if (joinedNameRowsRefs) db.joinedNameRows,
                    if (audioTextMapBooksRefs) db.audioTextMapBooks,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (parentId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.parentId,
                            referencedTable: $$ItemsTableReferences
                                ._parentIdTable(db),
                            referencedColumn: $$ItemsTableReferences
                                ._parentIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (bookPartsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          BookPart,
                          $BookPartsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._bookPartsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).bookPartsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (chaptersRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          Chapter,
                          $ChaptersTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._chaptersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).chaptersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (progressRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          ProgressData,
                          $ProgressTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._progressRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).progressRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (companionTextsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          CompanionTextRow,
                          $CompanionTextsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._companionTextsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).companionTextsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (textChapterMatchesRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          TextChapterMatchRow,
                          $TextChapterMatchesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._textChapterMatchesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).textChapterMatchesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (textReadingPositionsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          TextReadingPositionRow,
                          $TextReadingPositionsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._textReadingPositionsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).textReadingPositionsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (textCorrectionPointsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          TextCorrectionPointRow,
                          $TextCorrectionPointsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._textCorrectionPointsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).textCorrectionPointsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (textHeardPointsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          TextHeardPointRow,
                          $TextHeardPointsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._textHeardPointsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).textHeardPointsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (downloadsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          DownloadRow,
                          $DownloadsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._downloadsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).downloadsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'target_book_id',
                          typedResults: items,
                        ),
                      if (playQueueEntriesRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          PlayQueueRow,
                          $PlayQueueEntriesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._playQueueEntriesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).playQueueEntriesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (bookDetailRowsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          BookDetailRow,
                          $BookDetailRowsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._bookDetailRowsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).bookDetailRowsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (playedStretchesRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          PlayedStretchRow,
                          $PlayedStretchesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._playedStretchesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).playedStretchesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (heardBeforeAnswersRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          HeardBeforeAnswerRow,
                          $HeardBeforeAnswersTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._heardBeforeAnswersRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).heardBeforeAnswersRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (bookSummariesRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          BookSummaryRow,
                          $BookSummariesTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._bookSummariesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).bookSummariesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (chapterNameRowsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          ChapterNamesRow,
                          $ChapterNameRowsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._chapterNameRowsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).chapterNameRowsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (joinedNameRowsRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          JoinedNamesRow,
                          $JoinedNameRowsTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._joinedNameRowsRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).joinedNameRowsRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                      if (audioTextMapBooksRefs)
                        await $_getPrefetchedDataByColumns<
                          Item,
                          $ItemsTable,
                          AudioTextMapBookRow,
                          $AudioTextMapBooksTable
                        >(
                          currentTable: table,
                          referencedTable: $$ItemsTableReferences
                              ._audioTextMapBooksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$ItemsTableReferences(
                                db,
                                table,
                                p0,
                              ).audioTextMapBooksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'book_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$ItemsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ItemsTable,
      Item,
      $$ItemsTableFilterComposer,
      $$ItemsTableOrderingComposer,
      $$ItemsTableAnnotationComposer,
      $$ItemsTableCreateCompanionBuilder,
      $$ItemsTableUpdateCompanionBuilder,
      (Item, $$ItemsTableReferences),
      Item,
      PrefetchHooks Function({
        bool parentId,
        bool bookPartsRefs,
        bool chaptersRefs,
        bool progressRefs,
        bool companionTextsRefs,
        bool textChapterMatchesRefs,
        bool textReadingPositionsRefs,
        bool textCorrectionPointsRefs,
        bool textHeardPointsRefs,
        bool downloadsRefs,
        bool playQueueEntriesRefs,
        bool bookDetailRowsRefs,
        bool playedStretchesRefs,
        bool heardBeforeAnswersRefs,
        bool bookSummariesRefs,
        bool chapterNameRowsRefs,
        bool joinedNameRowsRefs,
        bool audioTextMapBooksRefs,
      })
    >;
typedef $$BookPartsTableCreateCompanionBuilder = BookPartsCompanion Function({
  required String id,
  required String bookId,
  required int partIndex,
  required String relativePath,
  Value<int> durationMs,
  Value<int> sizeBytes,
  Value<String?> documentUri,
  Value<String?> grantUri,
  Value<String?> displayName,
  Value<int?> modifiedAtMs,
  Value<int> rowid,
});
typedef $$BookPartsTableUpdateCompanionBuilder = BookPartsCompanion Function({
  Value<String> id,
  Value<String> bookId,
  Value<int> partIndex,
  Value<String> relativePath,
  Value<int> durationMs,
  Value<int> sizeBytes,
  Value<String?> documentUri,
  Value<String?> grantUri,
  Value<String?> displayName,
  Value<int?> modifiedAtMs,
  Value<int> rowid,
});

final class $$BookPartsTableReferences
    extends BaseReferences<_$LibraryDatabase, $BookPartsTable, BookPart> {
  $$BookPartsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('book_parts__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$AudioTextMapsTable, List<AudioTextMapRow>>
  _audioTextMapsRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.audioTextMaps,
        aliasName: 'book_parts__id__audio_text_maps__part_id',
      );

  $$AudioTextMapsTableProcessedTableManager get audioTextMapsRefs {
    final manager = $$AudioTextMapsTableTableManager(
      $_db,
      $_db.audioTextMaps,
    ).filter((f) => f.partId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_audioTextMapsRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$BookPartsTableFilterComposer
    extends Composer<_$LibraryDatabase, $BookPartsTable> {
  $$BookPartsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get partIndex => $composableBuilder(
    column: $table.partIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get documentUri => $composableBuilder(
    column: $table.documentUri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get grantUri => $composableBuilder(
    column: $table.grantUri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get modifiedAtMs => $composableBuilder(
    column: $table.modifiedAtMs,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> audioTextMapsRefs(
    Expression<bool> Function($$AudioTextMapsTableFilterComposer f) f,
  ) {
    final $$AudioTextMapsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.audioTextMaps,
      getReferencedColumn: (t) => t.partId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AudioTextMapsTableFilterComposer(
            $db: $db,
            $table: $db.audioTextMaps,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$BookPartsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $BookPartsTable> {
  $$BookPartsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get partIndex => $composableBuilder(
    column: $table.partIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get documentUri => $composableBuilder(
    column: $table.documentUri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get grantUri => $composableBuilder(
    column: $table.grantUri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get modifiedAtMs => $composableBuilder(
    column: $table.modifiedAtMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookPartsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $BookPartsTable> {
  $$BookPartsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get partIndex =>
      $composableBuilder(column: $table.partIndex, builder: (column) => column);

  GeneratedColumn<String> get relativePath => $composableBuilder(
    column: $table.relativePath,
    builder: (column) => column,
  );

  GeneratedColumn<int> get durationMs => $composableBuilder(
    column: $table.durationMs,
    builder: (column) => column,
  );

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get documentUri => $composableBuilder(
    column: $table.documentUri,
    builder: (column) => column,
  );

  GeneratedColumn<String> get grantUri =>
      $composableBuilder(column: $table.grantUri, builder: (column) => column);

  GeneratedColumn<String> get displayName => $composableBuilder(
    column: $table.displayName,
    builder: (column) => column,
  );

  GeneratedColumn<int> get modifiedAtMs => $composableBuilder(
    column: $table.modifiedAtMs,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> audioTextMapsRefs<T extends Object>(
    Expression<T> Function($$AudioTextMapsTableAnnotationComposer a) f,
  ) {
    final $$AudioTextMapsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.audioTextMaps,
      getReferencedColumn: (t) => t.partId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AudioTextMapsTableAnnotationComposer(
            $db: $db,
            $table: $db.audioTextMaps,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$BookPartsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $BookPartsTable,
          BookPart,
          $$BookPartsTableFilterComposer,
          $$BookPartsTableOrderingComposer,
          $$BookPartsTableAnnotationComposer,
          $$BookPartsTableCreateCompanionBuilder,
          $$BookPartsTableUpdateCompanionBuilder,
          (BookPart, $$BookPartsTableReferences),
          BookPart,
          PrefetchHooks Function({bool bookId, bool audioTextMapsRefs})
        > {
  $$BookPartsTableTableManager(_$LibraryDatabase db, $BookPartsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BookPartsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BookPartsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BookPartsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> bookId = const Value.absent(),
                Value<int> partIndex = const Value.absent(),
                Value<String> relativePath = const Value.absent(),
                Value<int> durationMs = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String?> documentUri = const Value.absent(),
                Value<String?> grantUri = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> modifiedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookPartsCompanion(
                id: id,
                bookId: bookId,
                partIndex: partIndex,
                relativePath: relativePath,
                durationMs: durationMs,
                sizeBytes: sizeBytes,
                documentUri: documentUri,
                grantUri: grantUri,
                displayName: displayName,
                modifiedAtMs: modifiedAtMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String bookId,
                required int partIndex,
                required String relativePath,
                Value<int> durationMs = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String?> documentUri = const Value.absent(),
                Value<String?> grantUri = const Value.absent(),
                Value<String?> displayName = const Value.absent(),
                Value<int?> modifiedAtMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookPartsCompanion.insert(
                id: id,
                bookId: bookId,
                partIndex: partIndex,
                relativePath: relativePath,
                durationMs: durationMs,
                sizeBytes: sizeBytes,
                documentUri: documentUri,
                grantUri: grantUri,
                displayName: displayName,
                modifiedAtMs: modifiedAtMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BookPartsTable, BookPart>(table),
                  $$BookPartsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false, audioTextMapsRefs = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [
                if (audioTextMapsRefs) db.audioTextMaps,
              ],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$BookPartsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$BookPartsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [
                  if (audioTextMapsRefs)
                    await $_getPrefetchedDataByColumns<
                      BookPart,
                      $BookPartsTable,
                      AudioTextMapRow,
                      $AudioTextMapsTable
                    >(
                      currentTable: table,
                      referencedTable: $$BookPartsTableReferences
                          ._audioTextMapsRefsTable(db),
                      managerFromTypedResult: (p0) =>
                          $$BookPartsTableReferences(
                            db,
                            table,
                            p0,
                          ).audioTextMapsRefs,
                      currentColumn: 'id',
                      referencedColumn: 'part_id',
                      typedResults: items,
                    ),
                ];
              },
            );
          },
        ),
      );
}

typedef $$BookPartsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $BookPartsTable,
      BookPart,
      $$BookPartsTableFilterComposer,
      $$BookPartsTableOrderingComposer,
      $$BookPartsTableAnnotationComposer,
      $$BookPartsTableCreateCompanionBuilder,
      $$BookPartsTableUpdateCompanionBuilder,
      (BookPart, $$BookPartsTableReferences),
      BookPart,
      PrefetchHooks Function({bool bookId, bool audioTextMapsRefs})
    >;
typedef $$LinkedGrantsTableCreateCompanionBuilder =
    LinkedGrantsCompanion Function({
      required String uri,
      required String kind,
      required int takenAt,
      Value<int> rowid,
    });
typedef $$LinkedGrantsTableUpdateCompanionBuilder =
    LinkedGrantsCompanion Function({
      Value<String> uri,
      Value<String> kind,
      Value<int> takenAt,
      Value<int> rowid,
    });

class $$LinkedGrantsTableFilterComposer
    extends Composer<_$LibraryDatabase, $LinkedGrantsTable> {
  $$LinkedGrantsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get uri => $composableBuilder(
    column: $table.uri,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get takenAt => $composableBuilder(
    column: $table.takenAt,
    builder: (column) => ColumnFilters(column),
  );
}

class $$LinkedGrantsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $LinkedGrantsTable> {
  $$LinkedGrantsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get uri => $composableBuilder(
    column: $table.uri,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get takenAt => $composableBuilder(
    column: $table.takenAt,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$LinkedGrantsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $LinkedGrantsTable> {
  $$LinkedGrantsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get uri =>
      $composableBuilder(column: $table.uri, builder: (column) => column);

  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<int> get takenAt =>
      $composableBuilder(column: $table.takenAt, builder: (column) => column);
}

class $$LinkedGrantsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $LinkedGrantsTable,
          LinkedGrant,
          $$LinkedGrantsTableFilterComposer,
          $$LinkedGrantsTableOrderingComposer,
          $$LinkedGrantsTableAnnotationComposer,
          $$LinkedGrantsTableCreateCompanionBuilder,
          $$LinkedGrantsTableUpdateCompanionBuilder,
          (
            LinkedGrant,
            BaseReferences<_$LibraryDatabase, $LinkedGrantsTable, LinkedGrant>,
          ),
          LinkedGrant,
          PrefetchHooks Function()
        > {
  $$LinkedGrantsTableTableManager(
    _$LibraryDatabase db,
    $LinkedGrantsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$LinkedGrantsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$LinkedGrantsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$LinkedGrantsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> uri = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<int> takenAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => LinkedGrantsCompanion(
                uri: uri,
                kind: kind,
                takenAt: takenAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String uri,
                required String kind,
                required int takenAt,
                Value<int> rowid = const Value.absent(),
              }) => LinkedGrantsCompanion.insert(
                uri: uri,
                kind: kind,
                takenAt: takenAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$LinkedGrantsTable, LinkedGrant>(table),
                  BaseReferences<
                    _$LibraryDatabase,
                    $LinkedGrantsTable,
                    LinkedGrant
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$LinkedGrantsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $LinkedGrantsTable,
      LinkedGrant,
      $$LinkedGrantsTableFilterComposer,
      $$LinkedGrantsTableOrderingComposer,
      $$LinkedGrantsTableAnnotationComposer,
      $$LinkedGrantsTableCreateCompanionBuilder,
      $$LinkedGrantsTableUpdateCompanionBuilder,
      (
        LinkedGrant,
        BaseReferences<_$LibraryDatabase, $LinkedGrantsTable, LinkedGrant>,
      ),
      LinkedGrant,
      PrefetchHooks Function()
    >;
typedef $$ChaptersTableCreateCompanionBuilder = ChaptersCompanion Function({
  required String id,
  required String bookId,
  required int chapterIndex,
  required String title,
  required int startMs,
  required int endMs,
  Value<int> rowid,
});
typedef $$ChaptersTableUpdateCompanionBuilder = ChaptersCompanion Function({
  Value<String> id,
  Value<String> bookId,
  Value<int> chapterIndex,
  Value<String> title,
  Value<int> startMs,
  Value<int> endMs,
  Value<int> rowid,
});

final class $$ChaptersTableReferences
    extends BaseReferences<_$LibraryDatabase, $ChaptersTable, Chapter> {
  $$ChaptersTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('chapters__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ChaptersTableFilterComposer
    extends Composer<_$LibraryDatabase, $ChaptersTable> {
  $$ChaptersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ChaptersTable> {
  $$ChaptersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ChaptersTable> {
  $$ChaptersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<int> get chapterIndex => $composableBuilder(
    column: $table.chapterIndex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChaptersTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ChaptersTable,
          Chapter,
          $$ChaptersTableFilterComposer,
          $$ChaptersTableOrderingComposer,
          $$ChaptersTableAnnotationComposer,
          $$ChaptersTableCreateCompanionBuilder,
          $$ChaptersTableUpdateCompanionBuilder,
          (Chapter, $$ChaptersTableReferences),
          Chapter,
          PrefetchHooks Function({bool bookId})
        > {
  $$ChaptersTableTableManager(_$LibraryDatabase db, $ChaptersTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChaptersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChaptersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChaptersTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> bookId = const Value.absent(),
                Value<int> chapterIndex = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChaptersCompanion(
                id: id,
                bookId: bookId,
                chapterIndex: chapterIndex,
                title: title,
                startMs: startMs,
                endMs: endMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String bookId,
                required int chapterIndex,
                required String title,
                required int startMs,
                required int endMs,
                Value<int> rowid = const Value.absent(),
              }) => ChaptersCompanion.insert(
                id: id,
                bookId: bookId,
                chapterIndex: chapterIndex,
                title: title,
                startMs: startMs,
                endMs: endMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChaptersTable, Chapter>(table),
                  $$ChaptersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$ChaptersTableReferences._bookIdTable(
                          db,
                        ),
                        referencedColumn: $$ChaptersTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ChaptersTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ChaptersTable,
      Chapter,
      $$ChaptersTableFilterComposer,
      $$ChaptersTableOrderingComposer,
      $$ChaptersTableAnnotationComposer,
      $$ChaptersTableCreateCompanionBuilder,
      $$ChaptersTableUpdateCompanionBuilder,
      (Chapter, $$ChaptersTableReferences),
      Chapter,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$ProgressTableCreateCompanionBuilder = ProgressCompanion Function({
  required String bookId,
  Value<int> positionMs,
  Value<bool> finished,
  Value<int?> positionBeforeFinishMs,
  Value<DateTime?> lastPauseAt,
  Value<double?> speed,
  Value<DateTime?> lastPlayedAt,
  Value<int> rowid,
});
typedef $$ProgressTableUpdateCompanionBuilder = ProgressCompanion Function({
  Value<String> bookId,
  Value<int> positionMs,
  Value<bool> finished,
  Value<int?> positionBeforeFinishMs,
  Value<DateTime?> lastPauseAt,
  Value<double?> speed,
  Value<DateTime?> lastPlayedAt,
  Value<int> rowid,
});

final class $$ProgressTableReferences
    extends BaseReferences<_$LibraryDatabase, $ProgressTable, ProgressData> {
  $$ProgressTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('progress__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ProgressTableFilterComposer
    extends Composer<_$LibraryDatabase, $ProgressTable> {
  $$ProgressTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get positionBeforeFinishMs => $composableBuilder(
    column: $table.positionBeforeFinishMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPauseAt => $composableBuilder(
    column: $table.lastPauseAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get speed => $composableBuilder(
    column: $table.speed,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProgressTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ProgressTable> {
  $$ProgressTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get finished => $composableBuilder(
    column: $table.finished,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get positionBeforeFinishMs => $composableBuilder(
    column: $table.positionBeforeFinishMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPauseAt => $composableBuilder(
    column: $table.lastPauseAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get speed => $composableBuilder(
    column: $table.speed,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProgressTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ProgressTable> {
  $$ProgressTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get positionMs => $composableBuilder(
    column: $table.positionMs,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get finished =>
      $composableBuilder(column: $table.finished, builder: (column) => column);

  GeneratedColumn<int> get positionBeforeFinishMs => $composableBuilder(
    column: $table.positionBeforeFinishMs,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get lastPauseAt => $composableBuilder(
    column: $table.lastPauseAt,
    builder: (column) => column,
  );

  GeneratedColumn<double> get speed =>
      $composableBuilder(column: $table.speed, builder: (column) => column);

  GeneratedColumn<DateTime> get lastPlayedAt => $composableBuilder(
    column: $table.lastPlayedAt,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ProgressTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ProgressTable,
          ProgressData,
          $$ProgressTableFilterComposer,
          $$ProgressTableOrderingComposer,
          $$ProgressTableAnnotationComposer,
          $$ProgressTableCreateCompanionBuilder,
          $$ProgressTableUpdateCompanionBuilder,
          (ProgressData, $$ProgressTableReferences),
          ProgressData,
          PrefetchHooks Function({bool bookId})
        > {
  $$ProgressTableTableManager(_$LibraryDatabase db, $ProgressTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ProgressTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ProgressTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ProgressTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> positionMs = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<int?> positionBeforeFinishMs = const Value.absent(),
                Value<DateTime?> lastPauseAt = const Value.absent(),
                Value<double?> speed = const Value.absent(),
                Value<DateTime?> lastPlayedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProgressCompanion(
                bookId: bookId,
                positionMs: positionMs,
                finished: finished,
                positionBeforeFinishMs: positionBeforeFinishMs,
                lastPauseAt: lastPauseAt,
                speed: speed,
                lastPlayedAt: lastPlayedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                Value<int> positionMs = const Value.absent(),
                Value<bool> finished = const Value.absent(),
                Value<int?> positionBeforeFinishMs = const Value.absent(),
                Value<DateTime?> lastPauseAt = const Value.absent(),
                Value<double?> speed = const Value.absent(),
                Value<DateTime?> lastPlayedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ProgressCompanion.insert(
                bookId: bookId,
                positionMs: positionMs,
                finished: finished,
                positionBeforeFinishMs: positionBeforeFinishMs,
                lastPauseAt: lastPauseAt,
                speed: speed,
                lastPlayedAt: lastPlayedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ProgressTable, ProgressData>(table),
                  $$ProgressTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$ProgressTableReferences._bookIdTable(
                          db,
                        ),
                        referencedColumn: $$ProgressTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ProgressTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ProgressTable,
      ProgressData,
      $$ProgressTableFilterComposer,
      $$ProgressTableOrderingComposer,
      $$ProgressTableAnnotationComposer,
      $$ProgressTableCreateCompanionBuilder,
      $$ProgressTableUpdateCompanionBuilder,
      (ProgressData, $$ProgressTableReferences),
      ProgressData,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$SettingsTableCreateCompanionBuilder = SettingsCompanion Function({
  required String key,
  required String value,
  Value<int> rowid,
});
typedef $$SettingsTableUpdateCompanionBuilder = SettingsCompanion Function({
  Value<String> key,
  Value<String> value,
  Value<int> rowid,
});

class $$SettingsTableFilterComposer
    extends Composer<_$LibraryDatabase, $SettingsTable> {
  $$SettingsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );
}

class $$SettingsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $SettingsTable> {
  $$SettingsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get key => $composableBuilder(
    column: $table.key,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$SettingsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $SettingsTable> {
  $$SettingsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get key =>
      $composableBuilder(column: $table.key, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);
}

class $$SettingsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $SettingsTable,
          Setting,
          $$SettingsTableFilterComposer,
          $$SettingsTableOrderingComposer,
          $$SettingsTableAnnotationComposer,
          $$SettingsTableCreateCompanionBuilder,
          $$SettingsTableUpdateCompanionBuilder,
          (Setting, BaseReferences<_$LibraryDatabase, $SettingsTable, Setting>),
          Setting,
          PrefetchHooks Function()
        > {
  $$SettingsTableTableManager(_$LibraryDatabase db, $SettingsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$SettingsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$SettingsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$SettingsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback: ({
            Value<String> key = const Value.absent(),
            Value<String> value = const Value.absent(),
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion(key: key, value: value, rowid: rowid),
          createCompanionCallback: ({
            required String key,
            required String value,
            Value<int> rowid = const Value.absent(),
          }) => SettingsCompanion.insert(key: key, value: value, rowid: rowid),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$SettingsTable, Setting>(table),
                  BaseReferences<_$LibraryDatabase, $SettingsTable, Setting>(
                    db,
                    table,
                    e,
                  ),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$SettingsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $SettingsTable,
      Setting,
      $$SettingsTableFilterComposer,
      $$SettingsTableOrderingComposer,
      $$SettingsTableAnnotationComposer,
      $$SettingsTableCreateCompanionBuilder,
      $$SettingsTableUpdateCompanionBuilder,
      (Setting, BaseReferences<_$LibraryDatabase, $SettingsTable, Setting>),
      Setting,
      PrefetchHooks Function()
    >;
typedef $$AcquisitionAttemptsTableCreateCompanionBuilder =
    AcquisitionAttemptsCompanion Function({
      required String id,
      required String pluginId,
      required String pluginName,
      required String sourceId,
      required String title,
      required String method,
      required int creditCost,
      Value<String> confirmationKind,
      required AcquisitionOutcome outcome,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      required int startedAt,
      Value<int?> finishedAt,
      Value<String?> libraryBookId,
      Value<int> rowid,
    });
typedef $$AcquisitionAttemptsTableUpdateCompanionBuilder =
    AcquisitionAttemptsCompanion Function({
      Value<String> id,
      Value<String> pluginId,
      Value<String> pluginName,
      Value<String> sourceId,
      Value<String> title,
      Value<String> method,
      Value<int> creditCost,
      Value<String> confirmationKind,
      Value<AcquisitionOutcome> outcome,
      Value<String?> errorCode,
      Value<String?> errorMessage,
      Value<int> startedAt,
      Value<int?> finishedAt,
      Value<String?> libraryBookId,
      Value<int> rowid,
    });

class $$AcquisitionAttemptsTableFilterComposer
    extends Composer<_$LibraryDatabase, $AcquisitionAttemptsTable> {
  $$AcquisitionAttemptsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginName => $composableBuilder(
    column: $table.pluginName,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get creditCost => $composableBuilder(
    column: $table.creditCost,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get confirmationKind => $composableBuilder(
    column: $table.confirmationKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<AcquisitionOutcome, AcquisitionOutcome, String>
  get outcome => $composableBuilder(
    column: $table.outcome,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get libraryBookId => $composableBuilder(
    column: $table.libraryBookId,
    builder: (column) => ColumnFilters(column),
  );
}

class $$AcquisitionAttemptsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $AcquisitionAttemptsTable> {
  $$AcquisitionAttemptsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginName => $composableBuilder(
    column: $table.pluginName,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceId => $composableBuilder(
    column: $table.sourceId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get method => $composableBuilder(
    column: $table.method,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get creditCost => $composableBuilder(
    column: $table.creditCost,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get confirmationKind => $composableBuilder(
    column: $table.confirmationKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get outcome => $composableBuilder(
    column: $table.outcome,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get startedAt => $composableBuilder(
    column: $table.startedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get libraryBookId => $composableBuilder(
    column: $table.libraryBookId,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$AcquisitionAttemptsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $AcquisitionAttemptsTable> {
  $$AcquisitionAttemptsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get pluginName => $composableBuilder(
    column: $table.pluginName,
    builder: (column) => column,
  );

  GeneratedColumn<String> get sourceId =>
      $composableBuilder(column: $table.sourceId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get method =>
      $composableBuilder(column: $table.method, builder: (column) => column);

  GeneratedColumn<int> get creditCost => $composableBuilder(
    column: $table.creditCost,
    builder: (column) => column,
  );

  GeneratedColumn<String> get confirmationKind => $composableBuilder(
    column: $table.confirmationKind,
    builder: (column) => column,
  );

  GeneratedColumnWithTypeConverter<AcquisitionOutcome, String> get outcome =>
      $composableBuilder(column: $table.outcome, builder: (column) => column);

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<String> get errorMessage => $composableBuilder(
    column: $table.errorMessage,
    builder: (column) => column,
  );

  GeneratedColumn<int> get startedAt =>
      $composableBuilder(column: $table.startedAt, builder: (column) => column);

  GeneratedColumn<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => column,
  );

  GeneratedColumn<String> get libraryBookId => $composableBuilder(
    column: $table.libraryBookId,
    builder: (column) => column,
  );
}

class $$AcquisitionAttemptsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $AcquisitionAttemptsTable,
          AcquisitionAttemptRow,
          $$AcquisitionAttemptsTableFilterComposer,
          $$AcquisitionAttemptsTableOrderingComposer,
          $$AcquisitionAttemptsTableAnnotationComposer,
          $$AcquisitionAttemptsTableCreateCompanionBuilder,
          $$AcquisitionAttemptsTableUpdateCompanionBuilder,
          (
            AcquisitionAttemptRow,
            BaseReferences<
              _$LibraryDatabase,
              $AcquisitionAttemptsTable,
              AcquisitionAttemptRow
            >,
          ),
          AcquisitionAttemptRow,
          PrefetchHooks Function()
        > {
  $$AcquisitionAttemptsTableTableManager(
    _$LibraryDatabase db,
    $AcquisitionAttemptsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AcquisitionAttemptsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AcquisitionAttemptsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$AcquisitionAttemptsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String> pluginId = const Value.absent(),
                Value<String> pluginName = const Value.absent(),
                Value<String> sourceId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> method = const Value.absent(),
                Value<int> creditCost = const Value.absent(),
                Value<String> confirmationKind = const Value.absent(),
                Value<AcquisitionOutcome> outcome = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                Value<int> startedAt = const Value.absent(),
                Value<int?> finishedAt = const Value.absent(),
                Value<String?> libraryBookId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AcquisitionAttemptsCompanion(
                id: id,
                pluginId: pluginId,
                pluginName: pluginName,
                sourceId: sourceId,
                title: title,
                method: method,
                creditCost: creditCost,
                confirmationKind: confirmationKind,
                outcome: outcome,
                errorCode: errorCode,
                errorMessage: errorMessage,
                startedAt: startedAt,
                finishedAt: finishedAt,
                libraryBookId: libraryBookId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required String pluginId,
                required String pluginName,
                required String sourceId,
                required String title,
                required String method,
                required int creditCost,
                Value<String> confirmationKind = const Value.absent(),
                required AcquisitionOutcome outcome,
                Value<String?> errorCode = const Value.absent(),
                Value<String?> errorMessage = const Value.absent(),
                required int startedAt,
                Value<int?> finishedAt = const Value.absent(),
                Value<String?> libraryBookId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AcquisitionAttemptsCompanion.insert(
                id: id,
                pluginId: pluginId,
                pluginName: pluginName,
                sourceId: sourceId,
                title: title,
                method: method,
                creditCost: creditCost,
                confirmationKind: confirmationKind,
                outcome: outcome,
                errorCode: errorCode,
                errorMessage: errorMessage,
                startedAt: startedAt,
                finishedAt: finishedAt,
                libraryBookId: libraryBookId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AcquisitionAttemptsTable, AcquisitionAttemptRow>(
                    table,
                  ),
                  BaseReferences<
                    _$LibraryDatabase,
                    $AcquisitionAttemptsTable,
                    AcquisitionAttemptRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$AcquisitionAttemptsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $AcquisitionAttemptsTable,
      AcquisitionAttemptRow,
      $$AcquisitionAttemptsTableFilterComposer,
      $$AcquisitionAttemptsTableOrderingComposer,
      $$AcquisitionAttemptsTableAnnotationComposer,
      $$AcquisitionAttemptsTableCreateCompanionBuilder,
      $$AcquisitionAttemptsTableUpdateCompanionBuilder,
      (
        AcquisitionAttemptRow,
        BaseReferences<
          _$LibraryDatabase,
          $AcquisitionAttemptsTable,
          AcquisitionAttemptRow
        >,
      ),
      AcquisitionAttemptRow,
      PrefetchHooks Function()
    >;
typedef $$CompanionTextsTableCreateCompanionBuilder =
    CompanionTextsCompanion Function({
      required String id,
      Value<String?> bookId,
      required String format,
      required String title,
      Value<String> authors,
      Value<String?> language,
      required String sourceKind,
      Value<String?> pluginId,
      Value<String?> pluginItemId,
      required int size,
      required String sha256,
      required int convertedVersion,
      Value<bool> wholeBookEstimate,
      required DateTime importedAt,
      Value<int> rowid,
    });
typedef $$CompanionTextsTableUpdateCompanionBuilder =
    CompanionTextsCompanion Function({
      Value<String> id,
      Value<String?> bookId,
      Value<String> format,
      Value<String> title,
      Value<String> authors,
      Value<String?> language,
      Value<String> sourceKind,
      Value<String?> pluginId,
      Value<String?> pluginItemId,
      Value<int> size,
      Value<String> sha256,
      Value<int> convertedVersion,
      Value<bool> wholeBookEstimate,
      Value<DateTime> importedAt,
      Value<int> rowid,
    });

final class $$CompanionTextsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $CompanionTextsTable,
          CompanionTextRow
        > {
  $$CompanionTextsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('companion_texts__book_id__items__id');

  $$ItemsTableProcessedTableManager? get bookId {
    final $_column = $_itemColumn<String>('book_id');
    if ($_column == null) return null;
    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$AudioTextMapBooksTable, List<AudioTextMapBookRow>>
  _audioTextMapBooksRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.audioTextMapBooks,
        aliasName: 'companion_texts__id__audio_text_map_books__text_id',
      );

  $$AudioTextMapBooksTableProcessedTableManager get audioTextMapBooksRefs {
    final manager = $$AudioTextMapBooksTableTableManager(
      $_db,
      $_db.audioTextMapBooks,
    ).filter((f) => f.textId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(
      _audioTextMapBooksRefsTable($_db),
    );
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$CompanionTextsTableFilterComposer
    extends Composer<_$LibraryDatabase, $CompanionTextsTable> {
  $$CompanionTextsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get format => $composableBuilder(
    column: $table.format,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get authors => $composableBuilder(
    column: $table.authors,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginItemId => $composableBuilder(
    column: $table.pluginItemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get convertedVersion => $composableBuilder(
    column: $table.convertedVersion,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get wholeBookEstimate => $composableBuilder(
    column: $table.wholeBookEstimate,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> audioTextMapBooksRefs(
    Expression<bool> Function($$AudioTextMapBooksTableFilterComposer f) f,
  ) {
    final $$AudioTextMapBooksTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.audioTextMapBooks,
      getReferencedColumn: (t) => t.textId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$AudioTextMapBooksTableFilterComposer(
            $db: $db,
            $table: $db.audioTextMapBooks,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$CompanionTextsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $CompanionTextsTable> {
  $$CompanionTextsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get format => $composableBuilder(
    column: $table.format,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get authors => $composableBuilder(
    column: $table.authors,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get language => $composableBuilder(
    column: $table.language,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginItemId => $composableBuilder(
    column: $table.pluginItemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get size => $composableBuilder(
    column: $table.size,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get convertedVersion => $composableBuilder(
    column: $table.convertedVersion,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get wholeBookEstimate => $composableBuilder(
    column: $table.wholeBookEstimate,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$CompanionTextsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $CompanionTextsTable> {
  $$CompanionTextsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumn<String> get format =>
      $composableBuilder(column: $table.format, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get authors =>
      $composableBuilder(column: $table.authors, builder: (column) => column);

  GeneratedColumn<String> get language =>
      $composableBuilder(column: $table.language, builder: (column) => column);

  GeneratedColumn<String> get sourceKind => $composableBuilder(
    column: $table.sourceKind,
    builder: (column) => column,
  );

  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get pluginItemId => $composableBuilder(
    column: $table.pluginItemId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get size =>
      $composableBuilder(column: $table.size, builder: (column) => column);

  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<int> get convertedVersion => $composableBuilder(
    column: $table.convertedVersion,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get wholeBookEstimate => $composableBuilder(
    column: $table.wholeBookEstimate,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get importedAt => $composableBuilder(
    column: $table.importedAt,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> audioTextMapBooksRefs<T extends Object>(
    Expression<T> Function($$AudioTextMapBooksTableAnnotationComposer a) f,
  ) {
    final $$AudioTextMapBooksTableAnnotationComposer composer =
        $composerBuilder(
          composer: this,
          getCurrentColumn: (t) => t.id,
          referencedTable: $db.audioTextMapBooks,
          getReferencedColumn: (t) => t.textId,
          builder:
              (
                joinBuilder, {
                $addJoinBuilderToRootComposer,
                $removeJoinBuilderFromRootComposer,
              }) => $$AudioTextMapBooksTableAnnotationComposer(
                $db: $db,
                $table: $db.audioTextMapBooks,
                $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
                joinBuilder: joinBuilder,
                $removeJoinBuilderFromRootComposer:
                    $removeJoinBuilderFromRootComposer,
              ),
        );
    return f(composer);
  }
}

class $$CompanionTextsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $CompanionTextsTable,
          CompanionTextRow,
          $$CompanionTextsTableFilterComposer,
          $$CompanionTextsTableOrderingComposer,
          $$CompanionTextsTableAnnotationComposer,
          $$CompanionTextsTableCreateCompanionBuilder,
          $$CompanionTextsTableUpdateCompanionBuilder,
          (CompanionTextRow, $$CompanionTextsTableReferences),
          CompanionTextRow,
          PrefetchHooks Function({bool bookId, bool audioTextMapBooksRefs})
        > {
  $$CompanionTextsTableTableManager(
    _$LibraryDatabase db,
    $CompanionTextsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$CompanionTextsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$CompanionTextsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$CompanionTextsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<String?> bookId = const Value.absent(),
                Value<String> format = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String> authors = const Value.absent(),
                Value<String?> language = const Value.absent(),
                Value<String> sourceKind = const Value.absent(),
                Value<String?> pluginId = const Value.absent(),
                Value<String?> pluginItemId = const Value.absent(),
                Value<int> size = const Value.absent(),
                Value<String> sha256 = const Value.absent(),
                Value<int> convertedVersion = const Value.absent(),
                Value<bool> wholeBookEstimate = const Value.absent(),
                Value<DateTime> importedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => CompanionTextsCompanion(
                id: id,
                bookId: bookId,
                format: format,
                title: title,
                authors: authors,
                language: language,
                sourceKind: sourceKind,
                pluginId: pluginId,
                pluginItemId: pluginItemId,
                size: size,
                sha256: sha256,
                convertedVersion: convertedVersion,
                wholeBookEstimate: wholeBookEstimate,
                importedAt: importedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                Value<String?> bookId = const Value.absent(),
                required String format,
                required String title,
                Value<String> authors = const Value.absent(),
                Value<String?> language = const Value.absent(),
                required String sourceKind,
                Value<String?> pluginId = const Value.absent(),
                Value<String?> pluginItemId = const Value.absent(),
                required int size,
                required String sha256,
                required int convertedVersion,
                Value<bool> wholeBookEstimate = const Value.absent(),
                required DateTime importedAt,
                Value<int> rowid = const Value.absent(),
              }) => CompanionTextsCompanion.insert(
                id: id,
                bookId: bookId,
                format: format,
                title: title,
                authors: authors,
                language: language,
                sourceKind: sourceKind,
                pluginId: pluginId,
                pluginItemId: pluginItemId,
                size: size,
                sha256: sha256,
                convertedVersion: convertedVersion,
                wholeBookEstimate: wholeBookEstimate,
                importedAt: importedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$CompanionTextsTable, CompanionTextRow>(table),
                  $$CompanionTextsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({bookId = false, audioTextMapBooksRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (audioTextMapBooksRefs) db.audioTextMapBooks,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (bookId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.bookId,
                            referencedTable: $$CompanionTextsTableReferences
                                ._bookIdTable(db),
                            referencedColumn: $$CompanionTextsTableReferences
                                ._bookIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (audioTextMapBooksRefs)
                        await $_getPrefetchedDataByColumns<
                          CompanionTextRow,
                          $CompanionTextsTable,
                          AudioTextMapBookRow,
                          $AudioTextMapBooksTable
                        >(
                          currentTable: table,
                          referencedTable: $$CompanionTextsTableReferences
                              ._audioTextMapBooksRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$CompanionTextsTableReferences(
                                db,
                                table,
                                p0,
                              ).audioTextMapBooksRefs,
                          currentColumn: 'id',
                          referencedColumn: 'text_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$CompanionTextsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $CompanionTextsTable,
      CompanionTextRow,
      $$CompanionTextsTableFilterComposer,
      $$CompanionTextsTableOrderingComposer,
      $$CompanionTextsTableAnnotationComposer,
      $$CompanionTextsTableCreateCompanionBuilder,
      $$CompanionTextsTableUpdateCompanionBuilder,
      (CompanionTextRow, $$CompanionTextsTableReferences),
      CompanionTextRow,
      PrefetchHooks Function({bool bookId, bool audioTextMapBooksRefs})
    >;
typedef $$TextChapterMatchesTableCreateCompanionBuilder =
    TextChapterMatchesCompanion Function({
      required String bookId,
      required int audioChapterIndex,
      Value<int?> textChapterIndex,
      required String origin,
      required double confidence,
      Value<int> rowid,
    });
typedef $$TextChapterMatchesTableUpdateCompanionBuilder =
    TextChapterMatchesCompanion Function({
      Value<String> bookId,
      Value<int> audioChapterIndex,
      Value<int?> textChapterIndex,
      Value<String> origin,
      Value<double> confidence,
      Value<int> rowid,
    });

final class $$TextChapterMatchesTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $TextChapterMatchesTable,
          TextChapterMatchRow
        > {
  $$TextChapterMatchesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('text_chapter_matches__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$TextChapterMatchesTableFilterComposer
    extends Composer<_$LibraryDatabase, $TextChapterMatchesTable> {
  $$TextChapterMatchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get audioChapterIndex => $composableBuilder(
    column: $table.audioChapterIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get textChapterIndex => $composableBuilder(
    column: $table.textChapterIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextChapterMatchesTableOrderingComposer
    extends Composer<_$LibraryDatabase, $TextChapterMatchesTable> {
  $$TextChapterMatchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get audioChapterIndex => $composableBuilder(
    column: $table.audioChapterIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get textChapterIndex => $composableBuilder(
    column: $table.textChapterIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextChapterMatchesTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $TextChapterMatchesTable> {
  $$TextChapterMatchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get audioChapterIndex => $composableBuilder(
    column: $table.audioChapterIndex,
    builder: (column) => column,
  );

  GeneratedColumn<int> get textChapterIndex => $composableBuilder(
    column: $table.textChapterIndex,
    builder: (column) => column,
  );

  GeneratedColumn<String> get origin =>
      $composableBuilder(column: $table.origin, builder: (column) => column);

  GeneratedColumn<double> get confidence => $composableBuilder(
    column: $table.confidence,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextChapterMatchesTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $TextChapterMatchesTable,
          TextChapterMatchRow,
          $$TextChapterMatchesTableFilterComposer,
          $$TextChapterMatchesTableOrderingComposer,
          $$TextChapterMatchesTableAnnotationComposer,
          $$TextChapterMatchesTableCreateCompanionBuilder,
          $$TextChapterMatchesTableUpdateCompanionBuilder,
          (TextChapterMatchRow, $$TextChapterMatchesTableReferences),
          TextChapterMatchRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$TextChapterMatchesTableTableManager(
    _$LibraryDatabase db,
    $TextChapterMatchesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TextChapterMatchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TextChapterMatchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TextChapterMatchesTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> audioChapterIndex = const Value.absent(),
                Value<int?> textChapterIndex = const Value.absent(),
                Value<String> origin = const Value.absent(),
                Value<double> confidence = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TextChapterMatchesCompanion(
                bookId: bookId,
                audioChapterIndex: audioChapterIndex,
                textChapterIndex: textChapterIndex,
                origin: origin,
                confidence: confidence,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required int audioChapterIndex,
                Value<int?> textChapterIndex = const Value.absent(),
                required String origin,
                required double confidence,
                Value<int> rowid = const Value.absent(),
              }) => TextChapterMatchesCompanion.insert(
                bookId: bookId,
                audioChapterIndex: audioChapterIndex,
                textChapterIndex: textChapterIndex,
                origin: origin,
                confidence: confidence,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TextChapterMatchesTable, TextChapterMatchRow>(
                    table,
                  ),
                  $$TextChapterMatchesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$TextChapterMatchesTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$TextChapterMatchesTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$TextChapterMatchesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $TextChapterMatchesTable,
      TextChapterMatchRow,
      $$TextChapterMatchesTableFilterComposer,
      $$TextChapterMatchesTableOrderingComposer,
      $$TextChapterMatchesTableAnnotationComposer,
      $$TextChapterMatchesTableCreateCompanionBuilder,
      $$TextChapterMatchesTableUpdateCompanionBuilder,
      (TextChapterMatchRow, $$TextChapterMatchesTableReferences),
      TextChapterMatchRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$TextReadingPositionsTableCreateCompanionBuilder =
    TextReadingPositionsCompanion Function({
      required String bookId,
      required int textChapter,
      required int blockIndex,
      Value<int> charOffset,
      required DateTime updatedAt,
      Value<int> rowid,
    });
typedef $$TextReadingPositionsTableUpdateCompanionBuilder =
    TextReadingPositionsCompanion Function({
      Value<String> bookId,
      Value<int> textChapter,
      Value<int> blockIndex,
      Value<int> charOffset,
      Value<DateTime> updatedAt,
      Value<int> rowid,
    });

final class $$TextReadingPositionsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $TextReadingPositionsTable,
          TextReadingPositionRow
        > {
  $$TextReadingPositionsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('text_reading_positions__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$TextReadingPositionsTableFilterComposer
    extends Composer<_$LibraryDatabase, $TextReadingPositionsTable> {
  $$TextReadingPositionsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get blockIndex => $composableBuilder(
    column: $table.blockIndex,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get charOffset => $composableBuilder(
    column: $table.charOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextReadingPositionsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $TextReadingPositionsTable> {
  $$TextReadingPositionsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get blockIndex => $composableBuilder(
    column: $table.blockIndex,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get charOffset => $composableBuilder(
    column: $table.charOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextReadingPositionsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $TextReadingPositionsTable> {
  $$TextReadingPositionsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get blockIndex => $composableBuilder(
    column: $table.blockIndex,
    builder: (column) => column,
  );

  GeneratedColumn<int> get charOffset => $composableBuilder(
    column: $table.charOffset,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextReadingPositionsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $TextReadingPositionsTable,
          TextReadingPositionRow,
          $$TextReadingPositionsTableFilterComposer,
          $$TextReadingPositionsTableOrderingComposer,
          $$TextReadingPositionsTableAnnotationComposer,
          $$TextReadingPositionsTableCreateCompanionBuilder,
          $$TextReadingPositionsTableUpdateCompanionBuilder,
          (TextReadingPositionRow, $$TextReadingPositionsTableReferences),
          TextReadingPositionRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$TextReadingPositionsTableTableManager(
    _$LibraryDatabase db,
    $TextReadingPositionsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TextReadingPositionsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TextReadingPositionsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$TextReadingPositionsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> textChapter = const Value.absent(),
                Value<int> blockIndex = const Value.absent(),
                Value<int> charOffset = const Value.absent(),
                Value<DateTime> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TextReadingPositionsCompanion(
                bookId: bookId,
                textChapter: textChapter,
                blockIndex: blockIndex,
                charOffset: charOffset,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required int textChapter,
                required int blockIndex,
                Value<int> charOffset = const Value.absent(),
                required DateTime updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => TextReadingPositionsCompanion.insert(
                bookId: bookId,
                textChapter: textChapter,
                blockIndex: blockIndex,
                charOffset: charOffset,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $TextReadingPositionsTable,
                    TextReadingPositionRow
                  >(table),
                  $$TextReadingPositionsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$TextReadingPositionsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$TextReadingPositionsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$TextReadingPositionsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $TextReadingPositionsTable,
      TextReadingPositionRow,
      $$TextReadingPositionsTableFilterComposer,
      $$TextReadingPositionsTableOrderingComposer,
      $$TextReadingPositionsTableAnnotationComposer,
      $$TextReadingPositionsTableCreateCompanionBuilder,
      $$TextReadingPositionsTableUpdateCompanionBuilder,
      (TextReadingPositionRow, $$TextReadingPositionsTableReferences),
      TextReadingPositionRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$TextCorrectionPointsTableCreateCompanionBuilder =
    TextCorrectionPointsCompanion Function({
      required String bookId,
      required String audioChapterId,
      required int audioMs,
      required int textBlock,
      required int wordOffset,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$TextCorrectionPointsTableUpdateCompanionBuilder =
    TextCorrectionPointsCompanion Function({
      Value<String> bookId,
      Value<String> audioChapterId,
      Value<int> audioMs,
      Value<int> textBlock,
      Value<int> wordOffset,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

final class $$TextCorrectionPointsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $TextCorrectionPointsTable,
          TextCorrectionPointRow
        > {
  $$TextCorrectionPointsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('text_correction_points__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$TextCorrectionPointsTableFilterComposer
    extends Composer<_$LibraryDatabase, $TextCorrectionPointsTable> {
  $$TextCorrectionPointsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get audioChapterId => $composableBuilder(
    column: $table.audioChapterId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get audioMs => $composableBuilder(
    column: $table.audioMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get textBlock => $composableBuilder(
    column: $table.textBlock,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get wordOffset => $composableBuilder(
    column: $table.wordOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextCorrectionPointsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $TextCorrectionPointsTable> {
  $$TextCorrectionPointsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get audioChapterId => $composableBuilder(
    column: $table.audioChapterId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get audioMs => $composableBuilder(
    column: $table.audioMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get textBlock => $composableBuilder(
    column: $table.textBlock,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get wordOffset => $composableBuilder(
    column: $table.wordOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextCorrectionPointsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $TextCorrectionPointsTable> {
  $$TextCorrectionPointsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get audioChapterId => $composableBuilder(
    column: $table.audioChapterId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get audioMs =>
      $composableBuilder(column: $table.audioMs, builder: (column) => column);

  GeneratedColumn<int> get textBlock =>
      $composableBuilder(column: $table.textBlock, builder: (column) => column);

  GeneratedColumn<int> get wordOffset => $composableBuilder(
    column: $table.wordOffset,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextCorrectionPointsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $TextCorrectionPointsTable,
          TextCorrectionPointRow,
          $$TextCorrectionPointsTableFilterComposer,
          $$TextCorrectionPointsTableOrderingComposer,
          $$TextCorrectionPointsTableAnnotationComposer,
          $$TextCorrectionPointsTableCreateCompanionBuilder,
          $$TextCorrectionPointsTableUpdateCompanionBuilder,
          (TextCorrectionPointRow, $$TextCorrectionPointsTableReferences),
          TextCorrectionPointRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$TextCorrectionPointsTableTableManager(
    _$LibraryDatabase db,
    $TextCorrectionPointsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TextCorrectionPointsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TextCorrectionPointsTableOrderingComposer(
                $db: db,
                $table: table,
              ),
          createComputedFieldComposer: () =>
              $$TextCorrectionPointsTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<String> audioChapterId = const Value.absent(),
                Value<int> audioMs = const Value.absent(),
                Value<int> textBlock = const Value.absent(),
                Value<int> wordOffset = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TextCorrectionPointsCompanion(
                bookId: bookId,
                audioChapterId: audioChapterId,
                audioMs: audioMs,
                textBlock: textBlock,
                wordOffset: wordOffset,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required String audioChapterId,
                required int audioMs,
                required int textBlock,
                required int wordOffset,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => TextCorrectionPointsCompanion.insert(
                bookId: bookId,
                audioChapterId: audioChapterId,
                audioMs: audioMs,
                textBlock: textBlock,
                wordOffset: wordOffset,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<
                    $TextCorrectionPointsTable,
                    TextCorrectionPointRow
                  >(table),
                  $$TextCorrectionPointsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$TextCorrectionPointsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$TextCorrectionPointsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$TextCorrectionPointsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $TextCorrectionPointsTable,
      TextCorrectionPointRow,
      $$TextCorrectionPointsTableFilterComposer,
      $$TextCorrectionPointsTableOrderingComposer,
      $$TextCorrectionPointsTableAnnotationComposer,
      $$TextCorrectionPointsTableCreateCompanionBuilder,
      $$TextCorrectionPointsTableUpdateCompanionBuilder,
      (TextCorrectionPointRow, $$TextCorrectionPointsTableReferences),
      TextCorrectionPointRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$TextHeardPointsTableCreateCompanionBuilder =
    TextHeardPointsCompanion Function({
      required String bookId,
      required String audioChapterId,
      required int audioMs,
      required int textBlock,
      required int wordOffset,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$TextHeardPointsTableUpdateCompanionBuilder =
    TextHeardPointsCompanion Function({
      Value<String> bookId,
      Value<String> audioChapterId,
      Value<int> audioMs,
      Value<int> textBlock,
      Value<int> wordOffset,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

final class $$TextHeardPointsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $TextHeardPointsTable,
          TextHeardPointRow
        > {
  $$TextHeardPointsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('text_heard_points__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$TextHeardPointsTableFilterComposer
    extends Composer<_$LibraryDatabase, $TextHeardPointsTable> {
  $$TextHeardPointsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get audioChapterId => $composableBuilder(
    column: $table.audioChapterId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get audioMs => $composableBuilder(
    column: $table.audioMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get textBlock => $composableBuilder(
    column: $table.textBlock,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get wordOffset => $composableBuilder(
    column: $table.wordOffset,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextHeardPointsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $TextHeardPointsTable> {
  $$TextHeardPointsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get audioChapterId => $composableBuilder(
    column: $table.audioChapterId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get audioMs => $composableBuilder(
    column: $table.audioMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get textBlock => $composableBuilder(
    column: $table.textBlock,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get wordOffset => $composableBuilder(
    column: $table.wordOffset,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextHeardPointsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $TextHeardPointsTable> {
  $$TextHeardPointsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get audioChapterId => $composableBuilder(
    column: $table.audioChapterId,
    builder: (column) => column,
  );

  GeneratedColumn<int> get audioMs =>
      $composableBuilder(column: $table.audioMs, builder: (column) => column);

  GeneratedColumn<int> get textBlock =>
      $composableBuilder(column: $table.textBlock, builder: (column) => column);

  GeneratedColumn<int> get wordOffset => $composableBuilder(
    column: $table.wordOffset,
    builder: (column) => column,
  );

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$TextHeardPointsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $TextHeardPointsTable,
          TextHeardPointRow,
          $$TextHeardPointsTableFilterComposer,
          $$TextHeardPointsTableOrderingComposer,
          $$TextHeardPointsTableAnnotationComposer,
          $$TextHeardPointsTableCreateCompanionBuilder,
          $$TextHeardPointsTableUpdateCompanionBuilder,
          (TextHeardPointRow, $$TextHeardPointsTableReferences),
          TextHeardPointRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$TextHeardPointsTableTableManager(
    _$LibraryDatabase db,
    $TextHeardPointsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$TextHeardPointsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$TextHeardPointsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$TextHeardPointsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<String> audioChapterId = const Value.absent(),
                Value<int> audioMs = const Value.absent(),
                Value<int> textBlock = const Value.absent(),
                Value<int> wordOffset = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => TextHeardPointsCompanion(
                bookId: bookId,
                audioChapterId: audioChapterId,
                audioMs: audioMs,
                textBlock: textBlock,
                wordOffset: wordOffset,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required String audioChapterId,
                required int audioMs,
                required int textBlock,
                required int wordOffset,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => TextHeardPointsCompanion.insert(
                bookId: bookId,
                audioChapterId: audioChapterId,
                audioMs: audioMs,
                textBlock: textBlock,
                wordOffset: wordOffset,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$TextHeardPointsTable, TextHeardPointRow>(table),
                  $$TextHeardPointsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$TextHeardPointsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$TextHeardPointsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$TextHeardPointsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $TextHeardPointsTable,
      TextHeardPointRow,
      $$TextHeardPointsTableFilterComposer,
      $$TextHeardPointsTableOrderingComposer,
      $$TextHeardPointsTableAnnotationComposer,
      $$TextHeardPointsTableCreateCompanionBuilder,
      $$TextHeardPointsTableUpdateCompanionBuilder,
      (TextHeardPointRow, $$TextHeardPointsTableReferences),
      TextHeardPointRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$RecentSearchesTableCreateCompanionBuilder =
    RecentSearchesCompanion Function({
      required String foldKey,
      required String query,
      required int lastUsed,
      Value<int> rowid,
    });
typedef $$RecentSearchesTableUpdateCompanionBuilder =
    RecentSearchesCompanion Function({
      Value<String> foldKey,
      Value<String> query,
      Value<int> lastUsed,
      Value<int> rowid,
    });

class $$RecentSearchesTableFilterComposer
    extends Composer<_$LibraryDatabase, $RecentSearchesTable> {
  $$RecentSearchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get foldKey => $composableBuilder(
    column: $table.foldKey,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get query => $composableBuilder(
    column: $table.query,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get lastUsed => $composableBuilder(
    column: $table.lastUsed,
    builder: (column) => ColumnFilters(column),
  );
}

class $$RecentSearchesTableOrderingComposer
    extends Composer<_$LibraryDatabase, $RecentSearchesTable> {
  $$RecentSearchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get foldKey => $composableBuilder(
    column: $table.foldKey,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get query => $composableBuilder(
    column: $table.query,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get lastUsed => $composableBuilder(
    column: $table.lastUsed,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$RecentSearchesTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $RecentSearchesTable> {
  $$RecentSearchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get foldKey =>
      $composableBuilder(column: $table.foldKey, builder: (column) => column);

  GeneratedColumn<String> get query =>
      $composableBuilder(column: $table.query, builder: (column) => column);

  GeneratedColumn<int> get lastUsed =>
      $composableBuilder(column: $table.lastUsed, builder: (column) => column);
}

class $$RecentSearchesTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $RecentSearchesTable,
          RecentSearchRow,
          $$RecentSearchesTableFilterComposer,
          $$RecentSearchesTableOrderingComposer,
          $$RecentSearchesTableAnnotationComposer,
          $$RecentSearchesTableCreateCompanionBuilder,
          $$RecentSearchesTableUpdateCompanionBuilder,
          (
            RecentSearchRow,
            BaseReferences<
              _$LibraryDatabase,
              $RecentSearchesTable,
              RecentSearchRow
            >,
          ),
          RecentSearchRow,
          PrefetchHooks Function()
        > {
  $$RecentSearchesTableTableManager(
    _$LibraryDatabase db,
    $RecentSearchesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$RecentSearchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$RecentSearchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$RecentSearchesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> foldKey = const Value.absent(),
                Value<String> query = const Value.absent(),
                Value<int> lastUsed = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => RecentSearchesCompanion(
                foldKey: foldKey,
                query: query,
                lastUsed: lastUsed,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String foldKey,
                required String query,
                required int lastUsed,
                Value<int> rowid = const Value.absent(),
              }) => RecentSearchesCompanion.insert(
                foldKey: foldKey,
                query: query,
                lastUsed: lastUsed,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$RecentSearchesTable, RecentSearchRow>(table),
                  BaseReferences<
                    _$LibraryDatabase,
                    $RecentSearchesTable,
                    RecentSearchRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$RecentSearchesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $RecentSearchesTable,
      RecentSearchRow,
      $$RecentSearchesTableFilterComposer,
      $$RecentSearchesTableOrderingComposer,
      $$RecentSearchesTableAnnotationComposer,
      $$RecentSearchesTableCreateCompanionBuilder,
      $$RecentSearchesTableUpdateCompanionBuilder,
      (
        RecentSearchRow,
        BaseReferences<
          _$LibraryDatabase,
          $RecentSearchesTable,
          RecentSearchRow
        >,
      ),
      RecentSearchRow,
      PrefetchHooks Function()
    >;
typedef $$DownloadsTableCreateCompanionBuilder = DownloadsCompanion Function({
  required String id,
  required DownloadKind kind,
  required String bookId,
  Value<String?> targetBookId,
  required String pluginId,
  required String itemId,
  required String title,
  Value<String?> author,
  required DownloadEntryState state,
  Value<String?> stateReason,
  Value<String?> attentionFix,
  required int queueOrder,
  Value<bool> cellularOnce,
  Value<String?> encryptionScheme,
  Value<String?> metadataJson,
  required int enqueuedAt,
  required int updatedAt,
  Value<int?> finishedAt,
  Value<int> rowid,
});
typedef $$DownloadsTableUpdateCompanionBuilder = DownloadsCompanion Function({
  Value<String> id,
  Value<DownloadKind> kind,
  Value<String> bookId,
  Value<String?> targetBookId,
  Value<String> pluginId,
  Value<String> itemId,
  Value<String> title,
  Value<String?> author,
  Value<DownloadEntryState> state,
  Value<String?> stateReason,
  Value<String?> attentionFix,
  Value<int> queueOrder,
  Value<bool> cellularOnce,
  Value<String?> encryptionScheme,
  Value<String?> metadataJson,
  Value<int> enqueuedAt,
  Value<int> updatedAt,
  Value<int?> finishedAt,
  Value<int> rowid,
});

final class $$DownloadsTableReferences
    extends BaseReferences<_$LibraryDatabase, $DownloadsTable, DownloadRow> {
  $$DownloadsTableReferences(super.$_db, super.$_table, super.$_typedResult);

  static $ItemsTable _targetBookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('downloads__target_book_id__items__id');

  $$ItemsTableProcessedTableManager? get targetBookId {
    final $_column = $_itemColumn<String>('target_book_id');
    if ($_column == null) return null;
    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_targetBookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static MultiTypedResultKey<$DownloadFilesTable, List<DownloadFileRow>>
  _downloadFilesRefsTable(_$LibraryDatabase db) =>
      MultiTypedResultKey.fromTable(
        db.downloadFiles,
        aliasName: 'downloads__id__download_files__entry_id',
      );

  $$DownloadFilesTableProcessedTableManager get downloadFilesRefs {
    final manager = $$DownloadFilesTableTableManager(
      $_db,
      $_db.downloadFiles,
    ).filter((f) => f.entryId.id.sqlEquals($_itemColumn<String>('id')!));

    final cache = $_typedResult.readTableOrNull(_downloadFilesRefsTable($_db));
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: cache),
    );
  }
}

class $$DownloadsTableFilterComposer
    extends Composer<_$LibraryDatabase, $DownloadsTable> {
  $$DownloadsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DownloadKind, DownloadKind, String> get kind =>
      $composableBuilder(
        column: $table.kind,
        builder: (column) => ColumnWithTypeConverterFilters(column),
      );

  ColumnFilters<String> get bookId => $composableBuilder(
    column: $table.bookId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DownloadEntryState, DownloadEntryState, String>
  get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<String> get stateReason => $composableBuilder(
    column: $table.stateReason,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get attentionFix => $composableBuilder(
    column: $table.attentionFix,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get queueOrder => $composableBuilder(
    column: $table.queueOrder,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get cellularOnce => $composableBuilder(
    column: $table.cellularOnce,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get encryptionScheme => $composableBuilder(
    column: $table.encryptionScheme,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get enqueuedAt => $composableBuilder(
    column: $table.enqueuedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get targetBookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetBookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<bool> downloadFilesRefs(
    Expression<bool> Function($$DownloadFilesTableFilterComposer f) f,
  ) {
    final $$DownloadFilesTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.downloadFiles,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadFilesTableFilterComposer(
            $db: $db,
            $table: $db.downloadFiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DownloadsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $DownloadsTable> {
  $$DownloadsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get id => $composableBuilder(
    column: $table.id,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get bookId => $composableBuilder(
    column: $table.bookId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get itemId => $composableBuilder(
    column: $table.itemId,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get title => $composableBuilder(
    column: $table.title,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get author => $composableBuilder(
    column: $table.author,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get stateReason => $composableBuilder(
    column: $table.stateReason,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get attentionFix => $composableBuilder(
    column: $table.attentionFix,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get queueOrder => $composableBuilder(
    column: $table.queueOrder,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get cellularOnce => $composableBuilder(
    column: $table.cellularOnce,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get encryptionScheme => $composableBuilder(
    column: $table.encryptionScheme,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get enqueuedAt => $composableBuilder(
    column: $table.enqueuedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get targetBookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetBookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DownloadsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $DownloadsTable> {
  $$DownloadsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get id =>
      $composableBuilder(column: $table.id, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DownloadKind, String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get bookId =>
      $composableBuilder(column: $table.bookId, builder: (column) => column);

  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  GeneratedColumn<String> get itemId =>
      $composableBuilder(column: $table.itemId, builder: (column) => column);

  GeneratedColumn<String> get title =>
      $composableBuilder(column: $table.title, builder: (column) => column);

  GeneratedColumn<String> get author =>
      $composableBuilder(column: $table.author, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DownloadEntryState, String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<String> get stateReason => $composableBuilder(
    column: $table.stateReason,
    builder: (column) => column,
  );

  GeneratedColumn<String> get attentionFix => $composableBuilder(
    column: $table.attentionFix,
    builder: (column) => column,
  );

  GeneratedColumn<int> get queueOrder => $composableBuilder(
    column: $table.queueOrder,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get cellularOnce => $composableBuilder(
    column: $table.cellularOnce,
    builder: (column) => column,
  );

  GeneratedColumn<String> get encryptionScheme => $composableBuilder(
    column: $table.encryptionScheme,
    builder: (column) => column,
  );

  GeneratedColumn<String> get metadataJson => $composableBuilder(
    column: $table.metadataJson,
    builder: (column) => column,
  );

  GeneratedColumn<int> get enqueuedAt => $composableBuilder(
    column: $table.enqueuedAt,
    builder: (column) => column,
  );

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  GeneratedColumn<int> get finishedAt => $composableBuilder(
    column: $table.finishedAt,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get targetBookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.targetBookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  Expression<T> downloadFilesRefs<T extends Object>(
    Expression<T> Function($$DownloadFilesTableAnnotationComposer a) f,
  ) {
    final $$DownloadFilesTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.id,
      referencedTable: $db.downloadFiles,
      getReferencedColumn: (t) => t.entryId,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadFilesTableAnnotationComposer(
            $db: $db,
            $table: $db.downloadFiles,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return f(composer);
  }
}

class $$DownloadsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $DownloadsTable,
          DownloadRow,
          $$DownloadsTableFilterComposer,
          $$DownloadsTableOrderingComposer,
          $$DownloadsTableAnnotationComposer,
          $$DownloadsTableCreateCompanionBuilder,
          $$DownloadsTableUpdateCompanionBuilder,
          (DownloadRow, $$DownloadsTableReferences),
          DownloadRow,
          PrefetchHooks Function({bool targetBookId, bool downloadFilesRefs})
        > {
  $$DownloadsTableTableManager(_$LibraryDatabase db, $DownloadsTable table)
    : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DownloadsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DownloadsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DownloadsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> id = const Value.absent(),
                Value<DownloadKind> kind = const Value.absent(),
                Value<String> bookId = const Value.absent(),
                Value<String?> targetBookId = const Value.absent(),
                Value<String> pluginId = const Value.absent(),
                Value<String> itemId = const Value.absent(),
                Value<String> title = const Value.absent(),
                Value<String?> author = const Value.absent(),
                Value<DownloadEntryState> state = const Value.absent(),
                Value<String?> stateReason = const Value.absent(),
                Value<String?> attentionFix = const Value.absent(),
                Value<int> queueOrder = const Value.absent(),
                Value<bool> cellularOnce = const Value.absent(),
                Value<String?> encryptionScheme = const Value.absent(),
                Value<String?> metadataJson = const Value.absent(),
                Value<int> enqueuedAt = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int?> finishedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadsCompanion(
                id: id,
                kind: kind,
                bookId: bookId,
                targetBookId: targetBookId,
                pluginId: pluginId,
                itemId: itemId,
                title: title,
                author: author,
                state: state,
                stateReason: stateReason,
                attentionFix: attentionFix,
                queueOrder: queueOrder,
                cellularOnce: cellularOnce,
                encryptionScheme: encryptionScheme,
                metadataJson: metadataJson,
                enqueuedAt: enqueuedAt,
                updatedAt: updatedAt,
                finishedAt: finishedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String id,
                required DownloadKind kind,
                required String bookId,
                Value<String?> targetBookId = const Value.absent(),
                required String pluginId,
                required String itemId,
                required String title,
                Value<String?> author = const Value.absent(),
                required DownloadEntryState state,
                Value<String?> stateReason = const Value.absent(),
                Value<String?> attentionFix = const Value.absent(),
                required int queueOrder,
                Value<bool> cellularOnce = const Value.absent(),
                Value<String?> encryptionScheme = const Value.absent(),
                Value<String?> metadataJson = const Value.absent(),
                required int enqueuedAt,
                required int updatedAt,
                Value<int?> finishedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadsCompanion.insert(
                id: id,
                kind: kind,
                bookId: bookId,
                targetBookId: targetBookId,
                pluginId: pluginId,
                itemId: itemId,
                title: title,
                author: author,
                state: state,
                stateReason: stateReason,
                attentionFix: attentionFix,
                queueOrder: queueOrder,
                cellularOnce: cellularOnce,
                encryptionScheme: encryptionScheme,
                metadataJson: metadataJson,
                enqueuedAt: enqueuedAt,
                updatedAt: updatedAt,
                finishedAt: finishedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DownloadsTable, DownloadRow>(table),
                  $$DownloadsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback:
              ({targetBookId = false, downloadFilesRefs = false}) {
                return PrefetchHooks(
                  db: db,
                  explicitlyWatchedTables: [
                    if (downloadFilesRefs) db.downloadFiles,
                  ],
                  addJoins:
                      <
                        T extends TableManagerState<
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic,
                          dynamic
                        >
                      >(state) {
                        if (targetBookId) {
                          state = state.withJoin(
                            currentTable: table,
                            currentColumn: table.targetBookId,
                            referencedTable: $$DownloadsTableReferences
                                ._targetBookIdTable(db),
                            referencedColumn: $$DownloadsTableReferences
                                ._targetBookIdTable(db)
                                .id,
                          ) as T;
                        }

                        return state;
                      },
                  getPrefetchedDataCallback: (items) async {
                    return [
                      if (downloadFilesRefs)
                        await $_getPrefetchedDataByColumns<
                          DownloadRow,
                          $DownloadsTable,
                          DownloadFileRow,
                          $DownloadFilesTable
                        >(
                          currentTable: table,
                          referencedTable: $$DownloadsTableReferences
                              ._downloadFilesRefsTable(db),
                          managerFromTypedResult: (p0) =>
                              $$DownloadsTableReferences(
                                db,
                                table,
                                p0,
                              ).downloadFilesRefs,
                          currentColumn: 'id',
                          referencedColumn: 'entry_id',
                          typedResults: items,
                        ),
                    ];
                  },
                );
              },
        ),
      );
}

typedef $$DownloadsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $DownloadsTable,
      DownloadRow,
      $$DownloadsTableFilterComposer,
      $$DownloadsTableOrderingComposer,
      $$DownloadsTableAnnotationComposer,
      $$DownloadsTableCreateCompanionBuilder,
      $$DownloadsTableUpdateCompanionBuilder,
      (DownloadRow, $$DownloadsTableReferences),
      DownloadRow,
      PrefetchHooks Function({bool targetBookId, bool downloadFilesRefs})
    >;
typedef $$DownloadFilesTableCreateCompanionBuilder =
    DownloadFilesCompanion Function({
      required String entryId,
      required int ordinal,
      required DownloadFileState state,
      required int sizeBytes,
      Value<String?> sha256,
      required String mimeType,
      Value<int> bytesDone,
      Value<String?> etag,
      Value<String?> lastModified,
      Value<int> attempts,
      Value<String?> errorCode,
      required int updatedAt,
      Value<int> rowid,
    });
typedef $$DownloadFilesTableUpdateCompanionBuilder =
    DownloadFilesCompanion Function({
      Value<String> entryId,
      Value<int> ordinal,
      Value<DownloadFileState> state,
      Value<int> sizeBytes,
      Value<String?> sha256,
      Value<String> mimeType,
      Value<int> bytesDone,
      Value<String?> etag,
      Value<String?> lastModified,
      Value<int> attempts,
      Value<String?> errorCode,
      Value<int> updatedAt,
      Value<int> rowid,
    });

final class $$DownloadFilesTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $DownloadFilesTable,
          DownloadFileRow
        > {
  $$DownloadFilesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $DownloadsTable _entryIdTable(_$LibraryDatabase db) =>
      db.downloads.createAlias('download_files__entry_id__downloads__id');

  $$DownloadsTableProcessedTableManager get entryId {
    final $_column = $_itemColumn<String>('entry_id')!;

    final manager = $$DownloadsTableTableManager(
      $_db,
      $_db.downloads,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_entryIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$DownloadFilesTableFilterComposer
    extends Composer<_$LibraryDatabase, $DownloadFilesTable> {
  $$DownloadFilesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get ordinal => $composableBuilder(
    column: $table.ordinal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnWithTypeConverterFilters<DownloadFileState, DownloadFileState, String>
  get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnWithTypeConverterFilters(column),
  );

  ColumnFilters<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get bytesDone => $composableBuilder(
    column: $table.bytesDone,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get etag => $composableBuilder(
    column: $table.etag,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get lastModified => $composableBuilder(
    column: $table.lastModified,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnFilters(column),
  );

  $$DownloadsTableFilterComposer get entryId {
    final $$DownloadsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.downloads,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadsTableFilterComposer(
            $db: $db,
            $table: $db.downloads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DownloadFilesTableOrderingComposer
    extends Composer<_$LibraryDatabase, $DownloadFilesTable> {
  $$DownloadFilesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get ordinal => $composableBuilder(
    column: $table.ordinal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get state => $composableBuilder(
    column: $table.state,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get sizeBytes => $composableBuilder(
    column: $table.sizeBytes,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get sha256 => $composableBuilder(
    column: $table.sha256,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get mimeType => $composableBuilder(
    column: $table.mimeType,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get bytesDone => $composableBuilder(
    column: $table.bytesDone,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get etag => $composableBuilder(
    column: $table.etag,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get lastModified => $composableBuilder(
    column: $table.lastModified,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get attempts => $composableBuilder(
    column: $table.attempts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get errorCode => $composableBuilder(
    column: $table.errorCode,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get updatedAt => $composableBuilder(
    column: $table.updatedAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$DownloadsTableOrderingComposer get entryId {
    final $$DownloadsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.downloads,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadsTableOrderingComposer(
            $db: $db,
            $table: $db.downloads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DownloadFilesTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $DownloadFilesTable> {
  $$DownloadFilesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get ordinal =>
      $composableBuilder(column: $table.ordinal, builder: (column) => column);

  GeneratedColumnWithTypeConverter<DownloadFileState, String> get state =>
      $composableBuilder(column: $table.state, builder: (column) => column);

  GeneratedColumn<int> get sizeBytes =>
      $composableBuilder(column: $table.sizeBytes, builder: (column) => column);

  GeneratedColumn<String> get sha256 =>
      $composableBuilder(column: $table.sha256, builder: (column) => column);

  GeneratedColumn<String> get mimeType =>
      $composableBuilder(column: $table.mimeType, builder: (column) => column);

  GeneratedColumn<int> get bytesDone =>
      $composableBuilder(column: $table.bytesDone, builder: (column) => column);

  GeneratedColumn<String> get etag =>
      $composableBuilder(column: $table.etag, builder: (column) => column);

  GeneratedColumn<String> get lastModified => $composableBuilder(
    column: $table.lastModified,
    builder: (column) => column,
  );

  GeneratedColumn<int> get attempts =>
      $composableBuilder(column: $table.attempts, builder: (column) => column);

  GeneratedColumn<String> get errorCode =>
      $composableBuilder(column: $table.errorCode, builder: (column) => column);

  GeneratedColumn<int> get updatedAt =>
      $composableBuilder(column: $table.updatedAt, builder: (column) => column);

  $$DownloadsTableAnnotationComposer get entryId {
    final $$DownloadsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.entryId,
      referencedTable: $db.downloads,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$DownloadsTableAnnotationComposer(
            $db: $db,
            $table: $db.downloads,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$DownloadFilesTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $DownloadFilesTable,
          DownloadFileRow,
          $$DownloadFilesTableFilterComposer,
          $$DownloadFilesTableOrderingComposer,
          $$DownloadFilesTableAnnotationComposer,
          $$DownloadFilesTableCreateCompanionBuilder,
          $$DownloadFilesTableUpdateCompanionBuilder,
          (DownloadFileRow, $$DownloadFilesTableReferences),
          DownloadFileRow,
          PrefetchHooks Function({bool entryId})
        > {
  $$DownloadFilesTableTableManager(
    _$LibraryDatabase db,
    $DownloadFilesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$DownloadFilesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$DownloadFilesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$DownloadFilesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> entryId = const Value.absent(),
                Value<int> ordinal = const Value.absent(),
                Value<DownloadFileState> state = const Value.absent(),
                Value<int> sizeBytes = const Value.absent(),
                Value<String?> sha256 = const Value.absent(),
                Value<String> mimeType = const Value.absent(),
                Value<int> bytesDone = const Value.absent(),
                Value<String?> etag = const Value.absent(),
                Value<String?> lastModified = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                Value<int> updatedAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => DownloadFilesCompanion(
                entryId: entryId,
                ordinal: ordinal,
                state: state,
                sizeBytes: sizeBytes,
                sha256: sha256,
                mimeType: mimeType,
                bytesDone: bytesDone,
                etag: etag,
                lastModified: lastModified,
                attempts: attempts,
                errorCode: errorCode,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String entryId,
                required int ordinal,
                required DownloadFileState state,
                required int sizeBytes,
                Value<String?> sha256 = const Value.absent(),
                required String mimeType,
                Value<int> bytesDone = const Value.absent(),
                Value<String?> etag = const Value.absent(),
                Value<String?> lastModified = const Value.absent(),
                Value<int> attempts = const Value.absent(),
                Value<String?> errorCode = const Value.absent(),
                required int updatedAt,
                Value<int> rowid = const Value.absent(),
              }) => DownloadFilesCompanion.insert(
                entryId: entryId,
                ordinal: ordinal,
                state: state,
                sizeBytes: sizeBytes,
                sha256: sha256,
                mimeType: mimeType,
                bytesDone: bytesDone,
                etag: etag,
                lastModified: lastModified,
                attempts: attempts,
                errorCode: errorCode,
                updatedAt: updatedAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$DownloadFilesTable, DownloadFileRow>(table),
                  $$DownloadFilesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({entryId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (entryId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.entryId,
                        referencedTable: $$DownloadFilesTableReferences
                            ._entryIdTable(db),
                        referencedColumn: $$DownloadFilesTableReferences
                            ._entryIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$DownloadFilesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $DownloadFilesTable,
      DownloadFileRow,
      $$DownloadFilesTableFilterComposer,
      $$DownloadFilesTableOrderingComposer,
      $$DownloadFilesTableAnnotationComposer,
      $$DownloadFilesTableCreateCompanionBuilder,
      $$DownloadFilesTableUpdateCompanionBuilder,
      (DownloadFileRow, $$DownloadFilesTableReferences),
      DownloadFileRow,
      PrefetchHooks Function({bool entryId})
    >;
typedef $$PlayQueueEntriesTableCreateCompanionBuilder =
    PlayQueueEntriesCompanion Function({
      required String bookId,
      required int position,
      Value<int> rowid,
    });
typedef $$PlayQueueEntriesTableUpdateCompanionBuilder =
    PlayQueueEntriesCompanion Function({
      Value<String> bookId,
      Value<int> position,
      Value<int> rowid,
    });

final class $$PlayQueueEntriesTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $PlayQueueEntriesTable,
          PlayQueueRow
        > {
  $$PlayQueueEntriesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('play_queue__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PlayQueueEntriesTableFilterComposer
    extends Composer<_$LibraryDatabase, $PlayQueueEntriesTable> {
  $$PlayQueueEntriesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayQueueEntriesTableOrderingComposer
    extends Composer<_$LibraryDatabase, $PlayQueueEntriesTable> {
  $$PlayQueueEntriesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get position => $composableBuilder(
    column: $table.position,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayQueueEntriesTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $PlayQueueEntriesTable> {
  $$PlayQueueEntriesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get position =>
      $composableBuilder(column: $table.position, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayQueueEntriesTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $PlayQueueEntriesTable,
          PlayQueueRow,
          $$PlayQueueEntriesTableFilterComposer,
          $$PlayQueueEntriesTableOrderingComposer,
          $$PlayQueueEntriesTableAnnotationComposer,
          $$PlayQueueEntriesTableCreateCompanionBuilder,
          $$PlayQueueEntriesTableUpdateCompanionBuilder,
          (PlayQueueRow, $$PlayQueueEntriesTableReferences),
          PlayQueueRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$PlayQueueEntriesTableTableManager(
    _$LibraryDatabase db,
    $PlayQueueEntriesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlayQueueEntriesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlayQueueEntriesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlayQueueEntriesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> position = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlayQueueEntriesCompanion(
                bookId: bookId,
                position: position,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required int position,
                Value<int> rowid = const Value.absent(),
              }) => PlayQueueEntriesCompanion.insert(
                bookId: bookId,
                position: position,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PlayQueueEntriesTable, PlayQueueRow>(table),
                  $$PlayQueueEntriesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$PlayQueueEntriesTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$PlayQueueEntriesTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PlayQueueEntriesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $PlayQueueEntriesTable,
      PlayQueueRow,
      $$PlayQueueEntriesTableFilterComposer,
      $$PlayQueueEntriesTableOrderingComposer,
      $$PlayQueueEntriesTableAnnotationComposer,
      $$PlayQueueEntriesTableCreateCompanionBuilder,
      $$PlayQueueEntriesTableUpdateCompanionBuilder,
      (PlayQueueRow, $$PlayQueueEntriesTableReferences),
      PlayQueueRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$BookDetailRowsTableCreateCompanionBuilder =
    BookDetailRowsCompanion Function({
      required String bookId,
      required String field,
      Value<String?> value,
      required String origin,
      Value<String?> pluginId,
      Value<int> rowid,
    });
typedef $$BookDetailRowsTableUpdateCompanionBuilder =
    BookDetailRowsCompanion Function({
      Value<String> bookId,
      Value<String> field,
      Value<String?> value,
      Value<String> origin,
      Value<String?> pluginId,
      Value<int> rowid,
    });

final class $$BookDetailRowsTableReferences
    extends
        BaseReferences<_$LibraryDatabase, $BookDetailRowsTable, BookDetailRow> {
  $$BookDetailRowsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('book_details__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$BookDetailRowsTableFilterComposer
    extends Composer<_$LibraryDatabase, $BookDetailRowsTable> {
  $$BookDetailRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get field => $composableBuilder(
    column: $table.field,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookDetailRowsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $BookDetailRowsTable> {
  $$BookDetailRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get field => $composableBuilder(
    column: $table.field,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get value => $composableBuilder(
    column: $table.value,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get origin => $composableBuilder(
    column: $table.origin,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get pluginId => $composableBuilder(
    column: $table.pluginId,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookDetailRowsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $BookDetailRowsTable> {
  $$BookDetailRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get field =>
      $composableBuilder(column: $table.field, builder: (column) => column);

  GeneratedColumn<String> get value =>
      $composableBuilder(column: $table.value, builder: (column) => column);

  GeneratedColumn<String> get origin =>
      $composableBuilder(column: $table.origin, builder: (column) => column);

  GeneratedColumn<String> get pluginId =>
      $composableBuilder(column: $table.pluginId, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookDetailRowsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $BookDetailRowsTable,
          BookDetailRow,
          $$BookDetailRowsTableFilterComposer,
          $$BookDetailRowsTableOrderingComposer,
          $$BookDetailRowsTableAnnotationComposer,
          $$BookDetailRowsTableCreateCompanionBuilder,
          $$BookDetailRowsTableUpdateCompanionBuilder,
          (BookDetailRow, $$BookDetailRowsTableReferences),
          BookDetailRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$BookDetailRowsTableTableManager(
    _$LibraryDatabase db,
    $BookDetailRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BookDetailRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BookDetailRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BookDetailRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<String> field = const Value.absent(),
                Value<String?> value = const Value.absent(),
                Value<String> origin = const Value.absent(),
                Value<String?> pluginId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookDetailRowsCompanion(
                bookId: bookId,
                field: field,
                value: value,
                origin: origin,
                pluginId: pluginId,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required String field,
                Value<String?> value = const Value.absent(),
                required String origin,
                Value<String?> pluginId = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookDetailRowsCompanion.insert(
                bookId: bookId,
                field: field,
                value: value,
                origin: origin,
                pluginId: pluginId,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BookDetailRowsTable, BookDetailRow>(table),
                  $$BookDetailRowsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$BookDetailRowsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$BookDetailRowsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$BookDetailRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $BookDetailRowsTable,
      BookDetailRow,
      $$BookDetailRowsTableFilterComposer,
      $$BookDetailRowsTableOrderingComposer,
      $$BookDetailRowsTableAnnotationComposer,
      $$BookDetailRowsTableCreateCompanionBuilder,
      $$BookDetailRowsTableUpdateCompanionBuilder,
      (BookDetailRow, $$BookDetailRowsTableReferences),
      BookDetailRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$PlayedStretchesTableCreateCompanionBuilder =
    PlayedStretchesCompanion Function({
      required String bookId,
      required int startMs,
      required int endMs,
      Value<int> rowid,
    });
typedef $$PlayedStretchesTableUpdateCompanionBuilder =
    PlayedStretchesCompanion Function({
      Value<String> bookId,
      Value<int> startMs,
      Value<int> endMs,
      Value<int> rowid,
    });

final class $$PlayedStretchesTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $PlayedStretchesTable,
          PlayedStretchRow
        > {
  $$PlayedStretchesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('played_stretches__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$PlayedStretchesTableFilterComposer
    extends Composer<_$LibraryDatabase, $PlayedStretchesTable> {
  $$PlayedStretchesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayedStretchesTableOrderingComposer
    extends Composer<_$LibraryDatabase, $PlayedStretchesTable> {
  $$PlayedStretchesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get startMs => $composableBuilder(
    column: $table.startMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get endMs => $composableBuilder(
    column: $table.endMs,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayedStretchesTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $PlayedStretchesTable> {
  $$PlayedStretchesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get startMs =>
      $composableBuilder(column: $table.startMs, builder: (column) => column);

  GeneratedColumn<int> get endMs =>
      $composableBuilder(column: $table.endMs, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$PlayedStretchesTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $PlayedStretchesTable,
          PlayedStretchRow,
          $$PlayedStretchesTableFilterComposer,
          $$PlayedStretchesTableOrderingComposer,
          $$PlayedStretchesTableAnnotationComposer,
          $$PlayedStretchesTableCreateCompanionBuilder,
          $$PlayedStretchesTableUpdateCompanionBuilder,
          (PlayedStretchRow, $$PlayedStretchesTableReferences),
          PlayedStretchRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$PlayedStretchesTableTableManager(
    _$LibraryDatabase db,
    $PlayedStretchesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$PlayedStretchesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$PlayedStretchesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$PlayedStretchesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> startMs = const Value.absent(),
                Value<int> endMs = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => PlayedStretchesCompanion(
                bookId: bookId,
                startMs: startMs,
                endMs: endMs,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required int startMs,
                required int endMs,
                Value<int> rowid = const Value.absent(),
              }) => PlayedStretchesCompanion.insert(
                bookId: bookId,
                startMs: startMs,
                endMs: endMs,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$PlayedStretchesTable, PlayedStretchRow>(table),
                  $$PlayedStretchesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$PlayedStretchesTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$PlayedStretchesTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$PlayedStretchesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $PlayedStretchesTable,
      PlayedStretchRow,
      $$PlayedStretchesTableFilterComposer,
      $$PlayedStretchesTableOrderingComposer,
      $$PlayedStretchesTableAnnotationComposer,
      $$PlayedStretchesTableCreateCompanionBuilder,
      $$PlayedStretchesTableUpdateCompanionBuilder,
      (PlayedStretchRow, $$PlayedStretchesTableReferences),
      PlayedStretchRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$HeardBeforeAnswersTableCreateCompanionBuilder =
    HeardBeforeAnswersCompanion Function({
      required String bookId,
      required bool heard,
      Value<int> rowid,
    });
typedef $$HeardBeforeAnswersTableUpdateCompanionBuilder =
    HeardBeforeAnswersCompanion Function({
      Value<String> bookId,
      Value<bool> heard,
      Value<int> rowid,
    });

final class $$HeardBeforeAnswersTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $HeardBeforeAnswersTable,
          HeardBeforeAnswerRow
        > {
  $$HeardBeforeAnswersTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('heard_before_answers__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$HeardBeforeAnswersTableFilterComposer
    extends Composer<_$LibraryDatabase, $HeardBeforeAnswersTable> {
  $$HeardBeforeAnswersTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<bool> get heard => $composableBuilder(
    column: $table.heard,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$HeardBeforeAnswersTableOrderingComposer
    extends Composer<_$LibraryDatabase, $HeardBeforeAnswersTable> {
  $$HeardBeforeAnswersTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<bool> get heard => $composableBuilder(
    column: $table.heard,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$HeardBeforeAnswersTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $HeardBeforeAnswersTable> {
  $$HeardBeforeAnswersTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<bool> get heard =>
      $composableBuilder(column: $table.heard, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$HeardBeforeAnswersTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $HeardBeforeAnswersTable,
          HeardBeforeAnswerRow,
          $$HeardBeforeAnswersTableFilterComposer,
          $$HeardBeforeAnswersTableOrderingComposer,
          $$HeardBeforeAnswersTableAnnotationComposer,
          $$HeardBeforeAnswersTableCreateCompanionBuilder,
          $$HeardBeforeAnswersTableUpdateCompanionBuilder,
          (HeardBeforeAnswerRow, $$HeardBeforeAnswersTableReferences),
          HeardBeforeAnswerRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$HeardBeforeAnswersTableTableManager(
    _$LibraryDatabase db,
    $HeardBeforeAnswersTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HeardBeforeAnswersTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HeardBeforeAnswersTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HeardBeforeAnswersTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<bool> heard = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HeardBeforeAnswersCompanion(
                bookId: bookId,
                heard: heard,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required bool heard,
                Value<int> rowid = const Value.absent(),
              }) => HeardBeforeAnswersCompanion.insert(
                bookId: bookId,
                heard: heard,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HeardBeforeAnswersTable, HeardBeforeAnswerRow>(
                    table,
                  ),
                  $$HeardBeforeAnswersTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$HeardBeforeAnswersTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$HeardBeforeAnswersTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$HeardBeforeAnswersTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $HeardBeforeAnswersTable,
      HeardBeforeAnswerRow,
      $$HeardBeforeAnswersTableFilterComposer,
      $$HeardBeforeAnswersTableOrderingComposer,
      $$HeardBeforeAnswersTableAnnotationComposer,
      $$HeardBeforeAnswersTableCreateCompanionBuilder,
      $$HeardBeforeAnswersTableUpdateCompanionBuilder,
      (HeardBeforeAnswerRow, $$HeardBeforeAnswersTableReferences),
      HeardBeforeAnswerRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$BookSummariesTableCreateCompanionBuilder =
    BookSummariesCompanion Function({
      required String bookId,
      required String kind,
      required String subject,
      Value<String?> name,
      required int audioChapter,
      required int textChapter,
      required int blockEnd,
      required String model,
      required String fingerprint,
      required String body,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$BookSummariesTableUpdateCompanionBuilder =
    BookSummariesCompanion Function({
      Value<String> bookId,
      Value<String> kind,
      Value<String> subject,
      Value<String?> name,
      Value<int> audioChapter,
      Value<int> textChapter,
      Value<int> blockEnd,
      Value<String> model,
      Value<String> fingerprint,
      Value<String> body,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

final class $$BookSummariesTableReferences
    extends
        BaseReferences<_$LibraryDatabase, $BookSummariesTable, BookSummaryRow> {
  $$BookSummariesTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('book_summaries__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$BookSummariesTableFilterComposer
    extends Composer<_$LibraryDatabase, $BookSummariesTable> {
  $$BookSummariesTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get audioChapter => $composableBuilder(
    column: $table.audioChapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get blockEnd => $composableBuilder(
    column: $table.blockEnd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookSummariesTableOrderingComposer
    extends Composer<_$LibraryDatabase, $BookSummariesTable> {
  $$BookSummariesTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get kind => $composableBuilder(
    column: $table.kind,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get subject => $composableBuilder(
    column: $table.subject,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get name => $composableBuilder(
    column: $table.name,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get audioChapter => $composableBuilder(
    column: $table.audioChapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get blockEnd => $composableBuilder(
    column: $table.blockEnd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookSummariesTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $BookSummariesTable> {
  $$BookSummariesTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get kind =>
      $composableBuilder(column: $table.kind, builder: (column) => column);

  GeneratedColumn<String> get subject =>
      $composableBuilder(column: $table.subject, builder: (column) => column);

  GeneratedColumn<String> get name =>
      $composableBuilder(column: $table.name, builder: (column) => column);

  GeneratedColumn<int> get audioChapter => $composableBuilder(
    column: $table.audioChapter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get blockEnd =>
      $composableBuilder(column: $table.blockEnd, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$BookSummariesTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $BookSummariesTable,
          BookSummaryRow,
          $$BookSummariesTableFilterComposer,
          $$BookSummariesTableOrderingComposer,
          $$BookSummariesTableAnnotationComposer,
          $$BookSummariesTableCreateCompanionBuilder,
          $$BookSummariesTableUpdateCompanionBuilder,
          (BookSummaryRow, $$BookSummariesTableReferences),
          BookSummaryRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$BookSummariesTableTableManager(
    _$LibraryDatabase db,
    $BookSummariesTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$BookSummariesTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$BookSummariesTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$BookSummariesTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<String> kind = const Value.absent(),
                Value<String> subject = const Value.absent(),
                Value<String?> name = const Value.absent(),
                Value<int> audioChapter = const Value.absent(),
                Value<int> textChapter = const Value.absent(),
                Value<int> blockEnd = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> fingerprint = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => BookSummariesCompanion(
                bookId: bookId,
                kind: kind,
                subject: subject,
                name: name,
                audioChapter: audioChapter,
                textChapter: textChapter,
                blockEnd: blockEnd,
                model: model,
                fingerprint: fingerprint,
                body: body,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required String kind,
                required String subject,
                Value<String?> name = const Value.absent(),
                required int audioChapter,
                required int textChapter,
                required int blockEnd,
                required String model,
                required String fingerprint,
                required String body,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => BookSummariesCompanion.insert(
                bookId: bookId,
                kind: kind,
                subject: subject,
                name: name,
                audioChapter: audioChapter,
                textChapter: textChapter,
                blockEnd: blockEnd,
                model: model,
                fingerprint: fingerprint,
                body: body,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$BookSummariesTable, BookSummaryRow>(table),
                  $$BookSummariesTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$BookSummariesTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$BookSummariesTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$BookSummariesTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $BookSummariesTable,
      BookSummaryRow,
      $$BookSummariesTableFilterComposer,
      $$BookSummariesTableOrderingComposer,
      $$BookSummariesTableAnnotationComposer,
      $$BookSummariesTableCreateCompanionBuilder,
      $$BookSummariesTableUpdateCompanionBuilder,
      (BookSummaryRow, $$BookSummariesTableReferences),
      BookSummaryRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$ChapterNameRowsTableCreateCompanionBuilder =
    ChapterNameRowsCompanion Function({
      required String bookId,
      required int textChapter,
      required int audioChapter,
      required int blockEnd,
      required String model,
      required String fingerprint,
      required String body,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$ChapterNameRowsTableUpdateCompanionBuilder =
    ChapterNameRowsCompanion Function({
      Value<String> bookId,
      Value<int> textChapter,
      Value<int> audioChapter,
      Value<int> blockEnd,
      Value<String> model,
      Value<String> fingerprint,
      Value<String> body,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

final class $$ChapterNameRowsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $ChapterNameRowsTable,
          ChapterNamesRow
        > {
  $$ChapterNameRowsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('chapter_names__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$ChapterNameRowsTableFilterComposer
    extends Composer<_$LibraryDatabase, $ChapterNameRowsTable> {
  $$ChapterNameRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get audioChapter => $composableBuilder(
    column: $table.audioChapter,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get blockEnd => $composableBuilder(
    column: $table.blockEnd,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChapterNameRowsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $ChapterNameRowsTable> {
  $$ChapterNameRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get audioChapter => $composableBuilder(
    column: $table.audioChapter,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get blockEnd => $composableBuilder(
    column: $table.blockEnd,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChapterNameRowsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $ChapterNameRowsTable> {
  $$ChapterNameRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get textChapter => $composableBuilder(
    column: $table.textChapter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get audioChapter => $composableBuilder(
    column: $table.audioChapter,
    builder: (column) => column,
  );

  GeneratedColumn<int> get blockEnd =>
      $composableBuilder(column: $table.blockEnd, builder: (column) => column);

  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$ChapterNameRowsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $ChapterNameRowsTable,
          ChapterNamesRow,
          $$ChapterNameRowsTableFilterComposer,
          $$ChapterNameRowsTableOrderingComposer,
          $$ChapterNameRowsTableAnnotationComposer,
          $$ChapterNameRowsTableCreateCompanionBuilder,
          $$ChapterNameRowsTableUpdateCompanionBuilder,
          (ChapterNamesRow, $$ChapterNameRowsTableReferences),
          ChapterNamesRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$ChapterNameRowsTableTableManager(
    _$LibraryDatabase db,
    $ChapterNameRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$ChapterNameRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$ChapterNameRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$ChapterNameRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<int> textChapter = const Value.absent(),
                Value<int> audioChapter = const Value.absent(),
                Value<int> blockEnd = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> fingerprint = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => ChapterNameRowsCompanion(
                bookId: bookId,
                textChapter: textChapter,
                audioChapter: audioChapter,
                blockEnd: blockEnd,
                model: model,
                fingerprint: fingerprint,
                body: body,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required int textChapter,
                required int audioChapter,
                required int blockEnd,
                required String model,
                required String fingerprint,
                required String body,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => ChapterNameRowsCompanion.insert(
                bookId: bookId,
                textChapter: textChapter,
                audioChapter: audioChapter,
                blockEnd: blockEnd,
                model: model,
                fingerprint: fingerprint,
                body: body,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$ChapterNameRowsTable, ChapterNamesRow>(table),
                  $$ChapterNameRowsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$ChapterNameRowsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$ChapterNameRowsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$ChapterNameRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $ChapterNameRowsTable,
      ChapterNamesRow,
      $$ChapterNameRowsTableFilterComposer,
      $$ChapterNameRowsTableOrderingComposer,
      $$ChapterNameRowsTableAnnotationComposer,
      $$ChapterNameRowsTableCreateCompanionBuilder,
      $$ChapterNameRowsTableUpdateCompanionBuilder,
      (ChapterNamesRow, $$ChapterNameRowsTableReferences),
      ChapterNamesRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$JoinedNameRowsTableCreateCompanionBuilder =
    JoinedNameRowsCompanion Function({
      required String bookId,
      required String model,
      required String fingerprint,
      required String body,
      required DateTime createdAt,
      Value<int> rowid,
    });
typedef $$JoinedNameRowsTableUpdateCompanionBuilder =
    JoinedNameRowsCompanion Function({
      Value<String> bookId,
      Value<String> model,
      Value<String> fingerprint,
      Value<String> body,
      Value<DateTime> createdAt,
      Value<int> rowid,
    });

final class $$JoinedNameRowsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $JoinedNameRowsTable,
          JoinedNamesRow
        > {
  $$JoinedNameRowsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('joined_names__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$JoinedNameRowsTableFilterComposer
    extends Composer<_$LibraryDatabase, $JoinedNameRowsTable> {
  $$JoinedNameRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$JoinedNameRowsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $JoinedNameRowsTable> {
  $$JoinedNameRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get model => $composableBuilder(
    column: $table.model,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<DateTime> get createdAt => $composableBuilder(
    column: $table.createdAt,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$JoinedNameRowsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $JoinedNameRowsTable> {
  $$JoinedNameRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get model =>
      $composableBuilder(column: $table.model, builder: (column) => column);

  GeneratedColumn<String> get fingerprint => $composableBuilder(
    column: $table.fingerprint,
    builder: (column) => column,
  );

  GeneratedColumn<String> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  GeneratedColumn<DateTime> get createdAt =>
      $composableBuilder(column: $table.createdAt, builder: (column) => column);

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$JoinedNameRowsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $JoinedNameRowsTable,
          JoinedNamesRow,
          $$JoinedNameRowsTableFilterComposer,
          $$JoinedNameRowsTableOrderingComposer,
          $$JoinedNameRowsTableAnnotationComposer,
          $$JoinedNameRowsTableCreateCompanionBuilder,
          $$JoinedNameRowsTableUpdateCompanionBuilder,
          (JoinedNamesRow, $$JoinedNameRowsTableReferences),
          JoinedNamesRow,
          PrefetchHooks Function({bool bookId})
        > {
  $$JoinedNameRowsTableTableManager(
    _$LibraryDatabase db,
    $JoinedNameRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$JoinedNameRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$JoinedNameRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$JoinedNameRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<String> model = const Value.absent(),
                Value<String> fingerprint = const Value.absent(),
                Value<String> body = const Value.absent(),
                Value<DateTime> createdAt = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => JoinedNameRowsCompanion(
                bookId: bookId,
                model: model,
                fingerprint: fingerprint,
                body: body,
                createdAt: createdAt,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required String model,
                required String fingerprint,
                required String body,
                required DateTime createdAt,
                Value<int> rowid = const Value.absent(),
              }) => JoinedNameRowsCompanion.insert(
                bookId: bookId,
                model: model,
                fingerprint: fingerprint,
                body: body,
                createdAt: createdAt,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$JoinedNameRowsTable, JoinedNamesRow>(table),
                  $$JoinedNameRowsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$JoinedNameRowsTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$JoinedNameRowsTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$JoinedNameRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $JoinedNameRowsTable,
      JoinedNamesRow,
      $$JoinedNameRowsTableFilterComposer,
      $$JoinedNameRowsTableOrderingComposer,
      $$JoinedNameRowsTableAnnotationComposer,
      $$JoinedNameRowsTableCreateCompanionBuilder,
      $$JoinedNameRowsTableUpdateCompanionBuilder,
      (JoinedNamesRow, $$JoinedNameRowsTableReferences),
      JoinedNamesRow,
      PrefetchHooks Function({bool bookId})
    >;
typedef $$AudioTextMapBooksTableCreateCompanionBuilder =
    AudioTextMapBooksCompanion Function({
      required String bookId,
      required String textId,
      required String textPrint,
      Value<bool> stopped,
      Value<String?> refusal,
      Value<String?> refusedAudio,
      Value<int> rowid,
    });
typedef $$AudioTextMapBooksTableUpdateCompanionBuilder =
    AudioTextMapBooksCompanion Function({
      Value<String> bookId,
      Value<String> textId,
      Value<String> textPrint,
      Value<bool> stopped,
      Value<String?> refusal,
      Value<String?> refusedAudio,
      Value<int> rowid,
    });

final class $$AudioTextMapBooksTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $AudioTextMapBooksTable,
          AudioTextMapBookRow
        > {
  $$AudioTextMapBooksTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $ItemsTable _bookIdTable(_$LibraryDatabase db) =>
      db.items.createAlias('audio_text_map_books__book_id__items__id');

  $$ItemsTableProcessedTableManager get bookId {
    final $_column = $_itemColumn<String>('book_id')!;

    final manager = $$ItemsTableTableManager(
      $_db,
      $_db.items,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_bookIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }

  static $CompanionTextsTable _textIdTable(_$LibraryDatabase db) => db
      .companionTexts
      .createAlias('audio_text_map_books__text_id__companion_texts__id');

  $$CompanionTextsTableProcessedTableManager get textId {
    final $_column = $_itemColumn<String>('text_id')!;

    final manager = $$CompanionTextsTableTableManager(
      $_db,
      $_db.companionTexts,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_textIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AudioTextMapBooksTableFilterComposer
    extends Composer<_$LibraryDatabase, $AudioTextMapBooksTable> {
  $$AudioTextMapBooksTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get textPrint => $composableBuilder(
    column: $table.textPrint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get stopped => $composableBuilder(
    column: $table.stopped,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get refusal => $composableBuilder(
    column: $table.refusal,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<String> get refusedAudio => $composableBuilder(
    column: $table.refusedAudio,
    builder: (column) => ColumnFilters(column),
  );

  $$ItemsTableFilterComposer get bookId {
    final $$ItemsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableFilterComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CompanionTextsTableFilterComposer get textId {
    final $$CompanionTextsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.textId,
      referencedTable: $db.companionTexts,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CompanionTextsTableFilterComposer(
            $db: $db,
            $table: $db.companionTexts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AudioTextMapBooksTableOrderingComposer
    extends Composer<_$LibraryDatabase, $AudioTextMapBooksTable> {
  $$AudioTextMapBooksTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get textPrint => $composableBuilder(
    column: $table.textPrint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get stopped => $composableBuilder(
    column: $table.stopped,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get refusal => $composableBuilder(
    column: $table.refusal,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<String> get refusedAudio => $composableBuilder(
    column: $table.refusedAudio,
    builder: (column) => ColumnOrderings(column),
  );

  $$ItemsTableOrderingComposer get bookId {
    final $$ItemsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableOrderingComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CompanionTextsTableOrderingComposer get textId {
    final $$CompanionTextsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.textId,
      referencedTable: $db.companionTexts,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CompanionTextsTableOrderingComposer(
            $db: $db,
            $table: $db.companionTexts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AudioTextMapBooksTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $AudioTextMapBooksTable> {
  $$AudioTextMapBooksTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get textPrint =>
      $composableBuilder(column: $table.textPrint, builder: (column) => column);

  GeneratedColumn<bool> get stopped =>
      $composableBuilder(column: $table.stopped, builder: (column) => column);

  GeneratedColumn<String> get refusal =>
      $composableBuilder(column: $table.refusal, builder: (column) => column);

  GeneratedColumn<String> get refusedAudio => $composableBuilder(
    column: $table.refusedAudio,
    builder: (column) => column,
  );

  $$ItemsTableAnnotationComposer get bookId {
    final $$ItemsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.bookId,
      referencedTable: $db.items,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$ItemsTableAnnotationComposer(
            $db: $db,
            $table: $db.items,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }

  $$CompanionTextsTableAnnotationComposer get textId {
    final $$CompanionTextsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.textId,
      referencedTable: $db.companionTexts,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$CompanionTextsTableAnnotationComposer(
            $db: $db,
            $table: $db.companionTexts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AudioTextMapBooksTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $AudioTextMapBooksTable,
          AudioTextMapBookRow,
          $$AudioTextMapBooksTableFilterComposer,
          $$AudioTextMapBooksTableOrderingComposer,
          $$AudioTextMapBooksTableAnnotationComposer,
          $$AudioTextMapBooksTableCreateCompanionBuilder,
          $$AudioTextMapBooksTableUpdateCompanionBuilder,
          (AudioTextMapBookRow, $$AudioTextMapBooksTableReferences),
          AudioTextMapBookRow,
          PrefetchHooks Function({bool bookId, bool textId})
        > {
  $$AudioTextMapBooksTableTableManager(
    _$LibraryDatabase db,
    $AudioTextMapBooksTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AudioTextMapBooksTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AudioTextMapBooksTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AudioTextMapBooksTableAnnotationComposer(
                $db: db,
                $table: table,
              ),
          updateCompanionCallback:
              ({
                Value<String> bookId = const Value.absent(),
                Value<String> textId = const Value.absent(),
                Value<String> textPrint = const Value.absent(),
                Value<bool> stopped = const Value.absent(),
                Value<String?> refusal = const Value.absent(),
                Value<String?> refusedAudio = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AudioTextMapBooksCompanion(
                bookId: bookId,
                textId: textId,
                textPrint: textPrint,
                stopped: stopped,
                refusal: refusal,
                refusedAudio: refusedAudio,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String bookId,
                required String textId,
                required String textPrint,
                Value<bool> stopped = const Value.absent(),
                Value<String?> refusal = const Value.absent(),
                Value<String?> refusedAudio = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AudioTextMapBooksCompanion.insert(
                bookId: bookId,
                textId: textId,
                textPrint: textPrint,
                stopped: stopped,
                refusal: refusal,
                refusedAudio: refusedAudio,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AudioTextMapBooksTable, AudioTextMapBookRow>(
                    table,
                  ),
                  $$AudioTextMapBooksTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({bookId = false, textId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (bookId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.bookId,
                        referencedTable: $$AudioTextMapBooksTableReferences
                            ._bookIdTable(db),
                        referencedColumn: $$AudioTextMapBooksTableReferences
                            ._bookIdTable(db)
                            .id,
                      ) as T;
                    }
                    if (textId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.textId,
                        referencedTable: $$AudioTextMapBooksTableReferences
                            ._textIdTable(db),
                        referencedColumn: $$AudioTextMapBooksTableReferences
                            ._textIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AudioTextMapBooksTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $AudioTextMapBooksTable,
      AudioTextMapBookRow,
      $$AudioTextMapBooksTableFilterComposer,
      $$AudioTextMapBooksTableOrderingComposer,
      $$AudioTextMapBooksTableAnnotationComposer,
      $$AudioTextMapBooksTableCreateCompanionBuilder,
      $$AudioTextMapBooksTableUpdateCompanionBuilder,
      (AudioTextMapBookRow, $$AudioTextMapBooksTableReferences),
      AudioTextMapBookRow,
      PrefetchHooks Function({bool bookId, bool textId})
    >;
typedef $$AudioTextMapsTableCreateCompanionBuilder =
    AudioTextMapsCompanion Function({
      required String partId,
      required String bookId,
      required String audioPrint,
      Value<bool> done,
      Value<int> starts,
      Value<bool> leftOut,
      Value<int?> version,
      Value<Uint8List?> body,
      Value<int> rowid,
    });
typedef $$AudioTextMapsTableUpdateCompanionBuilder =
    AudioTextMapsCompanion Function({
      Value<String> partId,
      Value<String> bookId,
      Value<String> audioPrint,
      Value<bool> done,
      Value<int> starts,
      Value<bool> leftOut,
      Value<int?> version,
      Value<Uint8List?> body,
      Value<int> rowid,
    });

final class $$AudioTextMapsTableReferences
    extends
        BaseReferences<
          _$LibraryDatabase,
          $AudioTextMapsTable,
          AudioTextMapRow
        > {
  $$AudioTextMapsTableReferences(
    super.$_db,
    super.$_table,
    super.$_typedResult,
  );

  static $BookPartsTable _partIdTable(_$LibraryDatabase db) =>
      db.bookParts.createAlias('audio_text_maps__part_id__book_parts__id');

  $$BookPartsTableProcessedTableManager get partId {
    final $_column = $_itemColumn<String>('part_id')!;

    final manager = $$BookPartsTableTableManager(
      $_db,
      $_db.bookParts,
    ).filter((f) => f.id.sqlEquals($_column));
    final item = $_typedResult.readTableOrNull(_partIdTable($_db));
    if (item == null) return manager;
    return ProcessedTableManager(
      manager.$state.copyWith(prefetchedData: [item]),
    );
  }
}

class $$AudioTextMapsTableFilterComposer
    extends Composer<_$LibraryDatabase, $AudioTextMapsTable> {
  $$AudioTextMapsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<String> get audioPrint => $composableBuilder(
    column: $table.audioPrint,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get starts => $composableBuilder(
    column: $table.starts,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<bool> get leftOut => $composableBuilder(
    column: $table.leftOut,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );

  $$BookPartsTableFilterComposer get partId {
    final $$BookPartsTableFilterComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.partId,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableFilterComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AudioTextMapsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $AudioTextMapsTable> {
  $$AudioTextMapsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<String> get audioPrint => $composableBuilder(
    column: $table.audioPrint,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get done => $composableBuilder(
    column: $table.done,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get starts => $composableBuilder(
    column: $table.starts,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<bool> get leftOut => $composableBuilder(
    column: $table.leftOut,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get version => $composableBuilder(
    column: $table.version,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );

  $$BookPartsTableOrderingComposer get partId {
    final $$BookPartsTableOrderingComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.partId,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableOrderingComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AudioTextMapsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $AudioTextMapsTable> {
  $$AudioTextMapsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<String> get audioPrint => $composableBuilder(
    column: $table.audioPrint,
    builder: (column) => column,
  );

  GeneratedColumn<bool> get done =>
      $composableBuilder(column: $table.done, builder: (column) => column);

  GeneratedColumn<int> get starts =>
      $composableBuilder(column: $table.starts, builder: (column) => column);

  GeneratedColumn<bool> get leftOut =>
      $composableBuilder(column: $table.leftOut, builder: (column) => column);

  GeneratedColumn<int> get version =>
      $composableBuilder(column: $table.version, builder: (column) => column);

  GeneratedColumn<Uint8List> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);

  $$BookPartsTableAnnotationComposer get partId {
    final $$BookPartsTableAnnotationComposer composer = $composerBuilder(
      composer: this,
      getCurrentColumn: (t) => t.partId,
      referencedTable: $db.bookParts,
      getReferencedColumn: (t) => t.id,
      builder:
          (
            joinBuilder, {
            $addJoinBuilderToRootComposer,
            $removeJoinBuilderFromRootComposer,
          }) => $$BookPartsTableAnnotationComposer(
            $db: $db,
            $table: $db.bookParts,
            $addJoinBuilderToRootComposer: $addJoinBuilderToRootComposer,
            joinBuilder: joinBuilder,
            $removeJoinBuilderFromRootComposer:
                $removeJoinBuilderFromRootComposer,
          ),
    );
    return composer;
  }
}

class $$AudioTextMapsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $AudioTextMapsTable,
          AudioTextMapRow,
          $$AudioTextMapsTableFilterComposer,
          $$AudioTextMapsTableOrderingComposer,
          $$AudioTextMapsTableAnnotationComposer,
          $$AudioTextMapsTableCreateCompanionBuilder,
          $$AudioTextMapsTableUpdateCompanionBuilder,
          (AudioTextMapRow, $$AudioTextMapsTableReferences),
          AudioTextMapRow,
          PrefetchHooks Function({bool partId})
        > {
  $$AudioTextMapsTableTableManager(
    _$LibraryDatabase db,
    $AudioTextMapsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$AudioTextMapsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$AudioTextMapsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$AudioTextMapsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> partId = const Value.absent(),
                Value<String> bookId = const Value.absent(),
                Value<String> audioPrint = const Value.absent(),
                Value<bool> done = const Value.absent(),
                Value<int> starts = const Value.absent(),
                Value<bool> leftOut = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<Uint8List?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AudioTextMapsCompanion(
                partId: partId,
                bookId: bookId,
                audioPrint: audioPrint,
                done: done,
                starts: starts,
                leftOut: leftOut,
                version: version,
                body: body,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String partId,
                required String bookId,
                required String audioPrint,
                Value<bool> done = const Value.absent(),
                Value<int> starts = const Value.absent(),
                Value<bool> leftOut = const Value.absent(),
                Value<int?> version = const Value.absent(),
                Value<Uint8List?> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => AudioTextMapsCompanion.insert(
                partId: partId,
                bookId: bookId,
                audioPrint: audioPrint,
                done: done,
                starts: starts,
                leftOut: leftOut,
                version: version,
                body: body,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$AudioTextMapsTable, AudioTextMapRow>(table),
                  $$AudioTextMapsTableReferences(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: ({partId = false}) {
            return PrefetchHooks(
              db: db,
              explicitlyWatchedTables: [],
              addJoins:
                  <
                    T extends TableManagerState<
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic,
                      dynamic
                    >
                  >(state) {
                    if (partId) {
                      state = state.withJoin(
                        currentTable: table,
                        currentColumn: table.partId,
                        referencedTable: $$AudioTextMapsTableReferences
                            ._partIdTable(db),
                        referencedColumn: $$AudioTextMapsTableReferences
                            ._partIdTable(db)
                            .id,
                      ) as T;
                    }

                    return state;
                  },
              getPrefetchedDataCallback: (items) async {
                return [];
              },
            );
          },
        ),
      );
}

typedef $$AudioTextMapsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $AudioTextMapsTable,
      AudioTextMapRow,
      $$AudioTextMapsTableFilterComposer,
      $$AudioTextMapsTableOrderingComposer,
      $$AudioTextMapsTableAnnotationComposer,
      $$AudioTextMapsTableCreateCompanionBuilder,
      $$AudioTextMapsTableUpdateCompanionBuilder,
      (AudioTextMapRow, $$AudioTextMapsTableReferences),
      AudioTextMapRow,
      PrefetchHooks Function({bool partId})
    >;
typedef $$HeardPieceRowsTableCreateCompanionBuilder =
    HeardPieceRowsCompanion Function({
      required String partId,
      required int fromMs,
      required int toMs,
      required Uint8List body,
      Value<int> rowid,
    });
typedef $$HeardPieceRowsTableUpdateCompanionBuilder =
    HeardPieceRowsCompanion Function({
      Value<String> partId,
      Value<int> fromMs,
      Value<int> toMs,
      Value<Uint8List> body,
      Value<int> rowid,
    });

class $$HeardPieceRowsTableFilterComposer
    extends Composer<_$LibraryDatabase, $HeardPieceRowsTable> {
  $$HeardPieceRowsTableFilterComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnFilters<int> get fromMs => $composableBuilder(
    column: $table.fromMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<int> get toMs => $composableBuilder(
    column: $table.toMs,
    builder: (column) => ColumnFilters(column),
  );

  ColumnFilters<Uint8List> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnFilters(column),
  );
}

class $$HeardPieceRowsTableOrderingComposer
    extends Composer<_$LibraryDatabase, $HeardPieceRowsTable> {
  $$HeardPieceRowsTableOrderingComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  ColumnOrderings<int> get fromMs => $composableBuilder(
    column: $table.fromMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<int> get toMs => $composableBuilder(
    column: $table.toMs,
    builder: (column) => ColumnOrderings(column),
  );

  ColumnOrderings<Uint8List> get body => $composableBuilder(
    column: $table.body,
    builder: (column) => ColumnOrderings(column),
  );
}

class $$HeardPieceRowsTableAnnotationComposer
    extends Composer<_$LibraryDatabase, $HeardPieceRowsTable> {
  $$HeardPieceRowsTableAnnotationComposer({
    required super.$db,
    required super.$table,
    super.joinBuilder,
    super.$addJoinBuilderToRootComposer,
    super.$removeJoinBuilderFromRootComposer,
  });
  GeneratedColumn<int> get fromMs =>
      $composableBuilder(column: $table.fromMs, builder: (column) => column);

  GeneratedColumn<int> get toMs =>
      $composableBuilder(column: $table.toMs, builder: (column) => column);

  GeneratedColumn<Uint8List> get body =>
      $composableBuilder(column: $table.body, builder: (column) => column);
}

class $$HeardPieceRowsTableTableManager
    extends
        RootTableManager<
          _$LibraryDatabase,
          $HeardPieceRowsTable,
          HeardPieceRow,
          $$HeardPieceRowsTableFilterComposer,
          $$HeardPieceRowsTableOrderingComposer,
          $$HeardPieceRowsTableAnnotationComposer,
          $$HeardPieceRowsTableCreateCompanionBuilder,
          $$HeardPieceRowsTableUpdateCompanionBuilder,
          (
            HeardPieceRow,
            BaseReferences<
              _$LibraryDatabase,
              $HeardPieceRowsTable,
              HeardPieceRow
            >,
          ),
          HeardPieceRow,
          PrefetchHooks Function()
        > {
  $$HeardPieceRowsTableTableManager(
    _$LibraryDatabase db,
    $HeardPieceRowsTable table,
  ) : super(
        TableManagerState(
          db: db,
          table: table,
          createFilteringComposer: () =>
              $$HeardPieceRowsTableFilterComposer($db: db, $table: table),
          createOrderingComposer: () =>
              $$HeardPieceRowsTableOrderingComposer($db: db, $table: table),
          createComputedFieldComposer: () =>
              $$HeardPieceRowsTableAnnotationComposer($db: db, $table: table),
          updateCompanionCallback:
              ({
                Value<String> partId = const Value.absent(),
                Value<int> fromMs = const Value.absent(),
                Value<int> toMs = const Value.absent(),
                Value<Uint8List> body = const Value.absent(),
                Value<int> rowid = const Value.absent(),
              }) => HeardPieceRowsCompanion(
                partId: partId,
                fromMs: fromMs,
                toMs: toMs,
                body: body,
                rowid: rowid,
              ),
          createCompanionCallback:
              ({
                required String partId,
                required int fromMs,
                required int toMs,
                required Uint8List body,
                Value<int> rowid = const Value.absent(),
              }) => HeardPieceRowsCompanion.insert(
                partId: partId,
                fromMs: fromMs,
                toMs: toMs,
                body: body,
                rowid: rowid,
              ),
          withReferenceMapper: (p0) => p0
              .map(
                (e) => (
                  e.readTable<$HeardPieceRowsTable, HeardPieceRow>(table),
                  BaseReferences<
                    _$LibraryDatabase,
                    $HeardPieceRowsTable,
                    HeardPieceRow
                  >(db, table, e),
                ),
              )
              .toList(),
          prefetchHooksCallback: null,
        ),
      );
}

typedef $$HeardPieceRowsTableProcessedTableManager =
    ProcessedTableManager<
      _$LibraryDatabase,
      $HeardPieceRowsTable,
      HeardPieceRow,
      $$HeardPieceRowsTableFilterComposer,
      $$HeardPieceRowsTableOrderingComposer,
      $$HeardPieceRowsTableAnnotationComposer,
      $$HeardPieceRowsTableCreateCompanionBuilder,
      $$HeardPieceRowsTableUpdateCompanionBuilder,
      (
        HeardPieceRow,
        BaseReferences<_$LibraryDatabase, $HeardPieceRowsTable, HeardPieceRow>,
      ),
      HeardPieceRow,
      PrefetchHooks Function()
    >;

class $LibraryDatabaseManager {
  final _$LibraryDatabase _db;
  $LibraryDatabaseManager(this._db);
  $$ItemsTableTableManager get items =>
      $$ItemsTableTableManager(_db, _db.items);
  $$BookPartsTableTableManager get bookParts =>
      $$BookPartsTableTableManager(_db, _db.bookParts);
  $$LinkedGrantsTableTableManager get linkedGrants =>
      $$LinkedGrantsTableTableManager(_db, _db.linkedGrants);
  $$ChaptersTableTableManager get chapters =>
      $$ChaptersTableTableManager(_db, _db.chapters);
  $$ProgressTableTableManager get progress =>
      $$ProgressTableTableManager(_db, _db.progress);
  $$SettingsTableTableManager get settings =>
      $$SettingsTableTableManager(_db, _db.settings);
  $$AcquisitionAttemptsTableTableManager get acquisitionAttempts =>
      $$AcquisitionAttemptsTableTableManager(_db, _db.acquisitionAttempts);
  $$CompanionTextsTableTableManager get companionTexts =>
      $$CompanionTextsTableTableManager(_db, _db.companionTexts);
  $$TextChapterMatchesTableTableManager get textChapterMatches =>
      $$TextChapterMatchesTableTableManager(_db, _db.textChapterMatches);
  $$TextReadingPositionsTableTableManager get textReadingPositions =>
      $$TextReadingPositionsTableTableManager(_db, _db.textReadingPositions);
  $$TextCorrectionPointsTableTableManager get textCorrectionPoints =>
      $$TextCorrectionPointsTableTableManager(_db, _db.textCorrectionPoints);
  $$TextHeardPointsTableTableManager get textHeardPoints =>
      $$TextHeardPointsTableTableManager(_db, _db.textHeardPoints);
  $$RecentSearchesTableTableManager get recentSearches =>
      $$RecentSearchesTableTableManager(_db, _db.recentSearches);
  $$DownloadsTableTableManager get downloads =>
      $$DownloadsTableTableManager(_db, _db.downloads);
  $$DownloadFilesTableTableManager get downloadFiles =>
      $$DownloadFilesTableTableManager(_db, _db.downloadFiles);
  $$PlayQueueEntriesTableTableManager get playQueueEntries =>
      $$PlayQueueEntriesTableTableManager(_db, _db.playQueueEntries);
  $$BookDetailRowsTableTableManager get bookDetailRows =>
      $$BookDetailRowsTableTableManager(_db, _db.bookDetailRows);
  $$PlayedStretchesTableTableManager get playedStretches =>
      $$PlayedStretchesTableTableManager(_db, _db.playedStretches);
  $$HeardBeforeAnswersTableTableManager get heardBeforeAnswers =>
      $$HeardBeforeAnswersTableTableManager(_db, _db.heardBeforeAnswers);
  $$BookSummariesTableTableManager get bookSummaries =>
      $$BookSummariesTableTableManager(_db, _db.bookSummaries);
  $$ChapterNameRowsTableTableManager get chapterNameRows =>
      $$ChapterNameRowsTableTableManager(_db, _db.chapterNameRows);
  $$JoinedNameRowsTableTableManager get joinedNameRows =>
      $$JoinedNameRowsTableTableManager(_db, _db.joinedNameRows);
  $$AudioTextMapBooksTableTableManager get audioTextMapBooks =>
      $$AudioTextMapBooksTableTableManager(_db, _db.audioTextMapBooks);
  $$AudioTextMapsTableTableManager get audioTextMaps =>
      $$AudioTextMapsTableTableManager(_db, _db.audioTextMaps);
  $$HeardPieceRowsTableTableManager get heardPieceRows =>
      $$HeardPieceRowsTableTableManager(_db, _db.heardPieceRows);
}
