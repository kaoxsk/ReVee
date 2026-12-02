#import <UIKit/UIKit.h>
#import <UniformTypeIdentifiers/UniformTypeIdentifiers.h>
#import <AVFoundation/AVFoundation.h>
#import <PhotosUI/PhotosUI.h>

#include <algorithm>
#include <cmath>
#include <cstdint>
#include <cstring>
#include <memory>
#include <vector>

#include "core/vsmile/vsmile.h"

static NSString * const kReVeeLibraryKey = @"ReVeeLibraryGames";
static NSString * const kReVeeROMFolder = @"ReVee/ROMs";
static NSString * const kReVeeCoverFolder = @"ReVee/Covers";

@protocol ReVeeJoystickDelegate <NSObject>
- (void)joystickX:(int)x y:(int)y;
@end

@interface ReVeeJoystickView : UIView
@property(nonatomic, assign) id<ReVeeJoystickDelegate> delegate;
@end

@implementation ReVeeJoystickView {
    UIView *_ring;
    UIView *_knob;
}

- (instancetype)init {
    self = [super init];
    if (self) {
        self.backgroundColor = UIColor.clearColor;

        _ring = [[UIView alloc] init];
        _ring.userInteractionEnabled = NO;
        _ring.backgroundColor = [UIColor colorWithRed:0.95 green:0.44 blue:0.06 alpha:1.0];
        _ring.layer.borderWidth = 4.0;
        _ring.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
        _ring.layer.shadowColor = UIColor.blackColor.CGColor;
        _ring.layer.shadowOpacity = 0.32;
        _ring.layer.shadowRadius = 8.0;
        _ring.layer.shadowOffset = CGSizeMake(0, 4);

        _knob = [[UIView alloc] init];
        _knob.userInteractionEnabled = NO;
        _knob.backgroundColor = [UIColor colorWithRed:0.24 green:0.21 blue:0.32 alpha:1.0];
        _knob.layer.borderWidth = 3.0;
        _knob.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.12].CGColor;
        _knob.layer.shadowColor = UIColor.blackColor.CGColor;
        _knob.layer.shadowOpacity = 0.38;
        _knob.layer.shadowRadius = 6.0;
        _knob.layer.shadowOffset = CGSizeMake(0, 3);

        [self addSubview:_ring];
        [self addSubview:_knob];
    }
    return self;
}

- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat side = MIN(self.bounds.size.width, self.bounds.size.height);
    CGFloat knobSide = side * 0.42;

    _ring.frame = CGRectMake(0, 0, side, side);
    _ring.center = CGPointMake(self.bounds.size.width / 2.0, self.bounds.size.height / 2.0);
    _ring.layer.cornerRadius = side / 2.0;

    if (CGRectEqualToRect(_knob.frame, CGRectZero)) {
        _knob.frame = CGRectMake(0, 0, knobSide, knobSide);
        _knob.center = CGPointMake(self.bounds.size.width / 2.0, self.bounds.size.height / 2.0);
    } else {
        _knob.bounds = CGRectMake(0, 0, knobSide, knobSide);
    }
    _knob.layer.cornerRadius = knobSide / 2.0;
}

- (void)updateWithTouch:(UITouch *)touch {
    CGPoint p = [touch locationInView:self];
    CGPoint c = CGPointMake(self.bounds.size.width / 2.0, self.bounds.size.height / 2.0);
    CGFloat dx = p.x - c.x;
    CGFloat dy = p.y - c.y;
    CGFloat maxDistance = MIN(self.bounds.size.width, self.bounds.size.height) * 0.29;
    CGFloat distance = sqrt(dx * dx + dy * dy);

    if (distance > maxDistance && distance > 0.0) {
        dx = dx / distance * maxDistance;
        dy = dy / distance * maxDistance;
    }

    _knob.center = CGPointMake(c.x + dx, c.y + dy);

    int x = std::clamp((int)lrint((dx / maxDistance) * 5.0), -5, 5);
    int y = std::clamp((int)lrint((-dy / maxDistance) * 5.0), -5, 5);
    [self.delegate joystickX:x y:y];
}

- (void)resetJoystick {
    [UIView animateWithDuration:0.08 animations:^{
        self->_knob.center = CGPointMake(self.bounds.size.width / 2.0, self.bounds.size.height / 2.0);
    }];
    [self.delegate joystickX:0 y:0];
}

- (void)touchesBegan:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self updateWithTouch:touches.anyObject]; }
- (void)touchesMoved:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self updateWithTouch:touches.anyObject]; }
- (void)touchesEnded:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self resetJoystick]; }
- (void)touchesCancelled:(NSSet<UITouch *> *)touches withEvent:(UIEvent *)event { [self resetJoystick]; }
@end

enum ReVeeButtonTag {
    ReVeeButtonRed = 1,
    ReVeeButtonYellow,
    ReVeeButtonBlue,
    ReVeeButtonGreen,
    ReVeeButtonEnter,
    ReVeeButtonHelp,
    ReVeeButtonABC,
    ReVeeButtonBack
};

@interface ReVeeViewController : UIViewController
<UIDocumentPickerDelegate, PHPickerViewControllerDelegate, ReVeeJoystickDelegate, UISearchBarDelegate>
@end

@implementation ReVeeViewController {
    UIView *_libraryRoot;
    UIScrollView *_libraryScroll;
    UIStackView *_libraryStack;
    UILabel *_emptyLabel;
    UISearchBar *_searchBar;
    NSMutableArray<NSDictionary *> *_libraryGames;
    NSArray<NSDictionary *> *_visibleGames;

    UIView *_playerRoot;
    UIImageView *_screenView;
    UILabel *_gameTitleLabel;
    CADisplayLink *_displayLink;
    ReVeeJoystickView *_joystick;

    std::unique_ptr<VSmile> _vsmile;
    VSmile::JoyInput _joyInput;
    std::vector<uint8_t> _rgbaBuffer;

    AVAudioEngine *_audioEngine;
    AVAudioPlayerNode *_audioPlayer;
    AVAudioFormat *_audioFormat;

    NSTimeInterval _emulationAccumulator;
    BOOL _choosingCover;
    NSString *_coverTargetROMPath;
    NSString *_currentROMPath;
}

- (UIColor *)bgColor {
    return [UIColor colorWithRed:0.055 green:0.055 blue:0.070 alpha:1.0];
}

- (UIColor *)panelColor {
    return [UIColor colorWithRed:0.10 green:0.10 blue:0.13 alpha:1.0];
}

- (void)viewDidLoad {
    [super viewDidLoad];
    self.overrideUserInterfaceStyle = UIUserInterfaceStyleDark;
    self.view.backgroundColor = [self bgColor];

    _rgbaBuffer.resize(320 * 240 * 4);
    _joyInput = VSmile::JoyInput{};
    _choosingCover = NO;

    [self loadPersistentLibrary];
    [self buildLibraryUI];
    [self buildPlayerUI];

    _libraryRoot.hidden = NO;
    _playerRoot.hidden = YES;
    [self reloadLibrary];
}

- (UIButton *)circleIcon:(NSString *)name action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.tintColor = UIColor.whiteColor;
    b.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.075];
    b.layer.cornerRadius = 23.0;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;
    [b setImage:[UIImage systemImageNamed:name] forState:UIControlStateNormal];
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [NSLayoutConstraint activateConstraints:@[
        [b.widthAnchor constraintEqualToConstant:46],
        [b.heightAnchor constraintEqualToConstant:46]
    ]];
    return b;
}


- (void)buildLibraryUI {
    _libraryRoot = [[UIView alloc] init];
    _libraryRoot.translatesAutoresizingMaskIntoConstraints = NO;
    _libraryRoot.backgroundColor = [self bgColor];
    [self.view addSubview:_libraryRoot];

    [NSLayoutConstraint activateConstraints:@[
        [_libraryRoot.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_libraryRoot.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_libraryRoot.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_libraryRoot.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    UILabel *logo = [[UILabel alloc] init];
    logo.translatesAutoresizingMaskIntoConstraints = NO;
    logo.text = @"ReVee";
    logo.textColor = UIColor.whiteColor;
    logo.font = [UIFont systemFontOfSize:31 weight:UIFontWeightHeavy];

    UIButton *plus = [self circleIcon:@"plus" action:@selector(openROM)];

    [_libraryRoot addSubview:logo];
    [_libraryRoot addSubview:plus];

    [NSLayoutConstraint activateConstraints:@[
        [logo.topAnchor constraintEqualToAnchor:_libraryRoot.safeAreaLayoutGuide.topAnchor constant:18],
        [logo.centerXAnchor constraintEqualToAnchor:_libraryRoot.centerXAnchor],
        [plus.centerYAnchor constraintEqualToAnchor:logo.centerYAnchor],
        [plus.leadingAnchor constraintEqualToAnchor:_libraryRoot.leadingAnchor constant:22]
    ]];

    _searchBar = [[UISearchBar alloc] init];
    _searchBar.translatesAutoresizingMaskIntoConstraints = NO;
    _searchBar.delegate = self;
    _searchBar.placeholder = @"Search Games";
    _searchBar.searchBarStyle = UISearchBarStyleMinimal;
    _searchBar.searchTextField.textColor = UIColor.whiteColor;
    _searchBar.searchTextField.backgroundColor = [UIColor colorWithWhite:1.0 alpha:0.045];
    [_libraryRoot addSubview:_searchBar];

    UILabel *section = [[UILabel alloc] init];
    section.translatesAutoresizingMaskIntoConstraints = NO;
    section.text = @"V.SMILE";
    section.textColor = UIColor.whiteColor;
    section.font = [UIFont systemFontOfSize:24 weight:UIFontWeightBold];
    [_libraryRoot addSubview:section];

    [NSLayoutConstraint activateConstraints:@[
        [_searchBar.topAnchor constraintEqualToAnchor:logo.bottomAnchor constant:22],
        [_searchBar.leadingAnchor constraintEqualToAnchor:_libraryRoot.leadingAnchor constant:18],
        [_searchBar.trailingAnchor constraintEqualToAnchor:_libraryRoot.trailingAnchor constant:-18],
        [_searchBar.heightAnchor constraintEqualToConstant:50],

        [section.topAnchor constraintEqualToAnchor:_searchBar.bottomAnchor constant:16],
        [section.leadingAnchor constraintEqualToAnchor:_libraryRoot.leadingAnchor constant:24]
    ]];

    _libraryScroll = [[UIScrollView alloc] init];
    _libraryScroll.translatesAutoresizingMaskIntoConstraints = NO;
    _libraryScroll.alwaysBounceVertical = YES;
    _libraryScroll.showsVerticalScrollIndicator = NO;
    [_libraryRoot addSubview:_libraryScroll];

    [NSLayoutConstraint activateConstraints:@[
        [_libraryScroll.topAnchor constraintEqualToAnchor:section.bottomAnchor constant:12],
        [_libraryScroll.leadingAnchor constraintEqualToAnchor:_libraryRoot.leadingAnchor],
        [_libraryScroll.trailingAnchor constraintEqualToAnchor:_libraryRoot.trailingAnchor],
        [_libraryScroll.bottomAnchor constraintEqualToAnchor:_libraryRoot.safeAreaLayoutGuide.bottomAnchor constant:-12]
    ]];

    _libraryStack = [[UIStackView alloc] init];
    _libraryStack.translatesAutoresizingMaskIntoConstraints = NO;
    _libraryStack.axis = UILayoutConstraintAxisVertical;
    _libraryStack.spacing = 16.0;
    [_libraryScroll addSubview:_libraryStack];

    [NSLayoutConstraint activateConstraints:@[
        [_libraryStack.topAnchor constraintEqualToAnchor:_libraryScroll.contentLayoutGuide.topAnchor],
        [_libraryStack.leadingAnchor constraintEqualToAnchor:_libraryScroll.contentLayoutGuide.leadingAnchor constant:24],
        [_libraryStack.trailingAnchor constraintEqualToAnchor:_libraryScroll.contentLayoutGuide.trailingAnchor constant:-24],
        [_libraryStack.bottomAnchor constraintEqualToAnchor:_libraryScroll.contentLayoutGuide.bottomAnchor constant:-18],
        [_libraryStack.widthAnchor constraintEqualToAnchor:_libraryScroll.frameLayoutGuide.widthAnchor constant:-48]
    ]];

    _emptyLabel = [[UILabel alloc] init];
    _emptyLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _emptyLabel.text = @"No games yet\nTap + to import a V.Smile ROM.";
    _emptyLabel.numberOfLines = 0;
    _emptyLabel.textAlignment = NSTextAlignmentCenter;
    _emptyLabel.textColor = [UIColor colorWithWhite:0.58 alpha:1.0];
    _emptyLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightMedium];
    [_libraryRoot addSubview:_emptyLabel];

    [NSLayoutConstraint activateConstraints:@[
        [_emptyLabel.centerXAnchor constraintEqualToAnchor:_libraryRoot.centerXAnchor],
        [_emptyLabel.centerYAnchor constraintEqualToAnchor:_libraryRoot.centerYAnchor constant:30]
    ]];
}

- (CGFloat)coverHeightToWidthRatioForGame:(NSDictionary *)game {
    NSString *coverPath = game[@"coverPath"];
    if (coverPath.length > 0) {
        UIImage *image = [UIImage imageWithContentsOfFile:coverPath];
        if (image && image.size.width > 0.0) {
            return image.size.height / image.size.width;
        }
    }
    return 1.0;
}

- (UIView *)gameCard:(NSDictionary *)game index:(NSInteger)index {
    UIView *card = [[UIView alloc] init];
    card.translatesAutoresizingMaskIntoConstraints = NO;

    UIButton *cover = [UIButton buttonWithType:UIButtonTypeCustom];
    cover.translatesAutoresizingMaskIntoConstraints = NO;
    cover.tag = index;
    cover.backgroundColor = [self panelColor];
    cover.layer.cornerRadius = 18.0;
    cover.clipsToBounds = YES;
    cover.layer.borderWidth = 1.0;
    cover.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.06].CGColor;
    [cover addTarget:self action:@selector(gameTapped:) forControlEvents:UIControlEventTouchUpInside];

    UILongPressGestureRecognizer *longPress = [[UILongPressGestureRecognizer alloc] initWithTarget:self action:@selector(gameCoverLongPressed:)];
    [cover addGestureRecognizer:longPress];

    UILabel *v = [[UILabel alloc] init];
    v.translatesAutoresizingMaskIntoConstraints = NO;
    v.text = @"V";
    v.textColor = [UIColor colorWithRed:0.73 green:0.62 blue:1.0 alpha:1.0];
    v.font = [UIFont systemFontOfSize:52 weight:UIFontWeightBlack];
    v.userInteractionEnabled = NO;
    [cover addSubview:v];

    UILabel *mini = [[UILabel alloc] init];
    mini.translatesAutoresizingMaskIntoConstraints = NO;
    mini.text = @"V.SMILE";
    mini.textColor = [UIColor colorWithWhite:0.72 alpha:1.0];
    mini.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    mini.userInteractionEnabled = NO;
    [cover addSubview:mini];

    NSString *coverPath = game[@"coverPath"];
    if (coverPath.length > 0) {
        UIImage *coverImage = [UIImage imageWithContentsOfFile:coverPath];
        if (coverImage) {
            // UIButton background images are stretched to the button bounds. Use a
            // dedicated image view instead so arbitrary box art keeps its aspect ratio.
            UIImageView *coverImageView = [[UIImageView alloc] initWithImage:coverImage];
            coverImageView.translatesAutoresizingMaskIntoConstraints = NO;
            coverImageView.contentMode = UIViewContentModeScaleAspectFit;
            coverImageView.clipsToBounds = YES;
            coverImageView.userInteractionEnabled = NO;
            [cover insertSubview:coverImageView atIndex:0];
            [NSLayoutConstraint activateConstraints:@[
                [coverImageView.topAnchor constraintEqualToAnchor:cover.topAnchor],
                [coverImageView.leadingAnchor constraintEqualToAnchor:cover.leadingAnchor],
                [coverImageView.trailingAnchor constraintEqualToAnchor:cover.trailingAnchor],
                [coverImageView.bottomAnchor constraintEqualToAnchor:cover.bottomAnchor]
            ]];
            v.hidden = YES;
            mini.hidden = YES;
#if !__has_feature(objc_arc)
            [coverImageView release];
#endif
        }
    }

    UILabel *title = [[UILabel alloc] init];
    title.translatesAutoresizingMaskIntoConstraints = NO;
    title.text = game[@"name"] ?: @"V.Smile Game";
    title.textColor = [UIColor colorWithWhite:0.82 alpha:1.0];
    title.font = [UIFont systemFontOfSize:13 weight:UIFontWeightMedium];
    title.numberOfLines = 2;

    [card addSubview:cover];
    [card addSubview:title];

    [NSLayoutConstraint activateConstraints:@[
        [cover.topAnchor constraintEqualToAnchor:card.topAnchor],
        [cover.leadingAnchor constraintEqualToAnchor:card.leadingAnchor],
        [cover.trailingAnchor constraintEqualToAnchor:card.trailingAnchor],
        [cover.heightAnchor constraintEqualToAnchor:cover.widthAnchor multiplier:[self coverHeightToWidthRatioForGame:game]],

        [v.centerXAnchor constraintEqualToAnchor:cover.centerXAnchor],
        [v.centerYAnchor constraintEqualToAnchor:cover.centerYAnchor constant:-8],
        [mini.topAnchor constraintEqualToAnchor:v.bottomAnchor constant:-4],
        [mini.centerXAnchor constraintEqualToAnchor:cover.centerXAnchor],

        [title.topAnchor constraintEqualToAnchor:cover.bottomAnchor constant:8],
        [title.leadingAnchor constraintEqualToAnchor:card.leadingAnchor constant:4],
        [title.trailingAnchor constraintEqualToAnchor:card.trailingAnchor constant:-4],
        [title.bottomAnchor constraintLessThanOrEqualToAnchor:card.bottomAnchor]
    ]];

    return card;
}

- (void)reloadLibrary {
    for (UIView *view in _libraryStack.arrangedSubviews) {
        [_libraryStack removeArrangedSubview:view];
        [view removeFromSuperview];
    }

    NSString *q = _searchBar.text ?: @"";

#if !__has_feature(objc_arc)
[_visibleGames release];
#endif

if (q.length == 0) {
    _visibleGames = [_libraryGames copy];
} else {
    NSPredicate *pred =
        [NSPredicate predicateWithBlock:^BOOL(
            NSDictionary *game,
            NSDictionary *bindings) {

            NSString *name = game[@"name"] ?: @"";

            return
                [name rangeOfString:q
                           options:NSCaseInsensitiveSearch]
                    .location != NSNotFound;
        }];

    _visibleGames =
        [[_libraryGames filteredArrayUsingPredicate:pred] copy];
}

    _emptyLabel.hidden = (_libraryGames.count != 0);

    CGFloat cardWidth =
        (UIScreen.mainScreen.bounds.size.width - 48.0 - 14.0) / 2.0;

    for (NSInteger i = 0; i < _visibleGames.count; i += 2) {
        UIStackView *row = [[UIStackView alloc] init];
        row.axis = UILayoutConstraintAxisHorizontal;
        row.spacing = 14.0;
        row.distribution = UIStackViewDistributionFillEqually;

        UIView *left = [self gameCard:_visibleGames[i] index:i];
        [row addArrangedSubview:left];
        [left.heightAnchor constraintEqualToConstant:(cardWidth * [self coverHeightToWidthRatioForGame:_visibleGames[i]]) + 46.0].active = YES;

        if (i + 1 < _visibleGames.count) {
            UIView *right = [self gameCard:_visibleGames[i + 1] index:i + 1];
            [row addArrangedSubview:right];
            [right.heightAnchor constraintEqualToConstant:(cardWidth * [self coverHeightToWidthRatioForGame:_visibleGames[i + 1]]) + 46.0].active = YES;
        } else {
            UIView *spacer = [[UIView alloc] init];
            [row addArrangedSubview:spacer];
        }

        [_libraryStack addArrangedSubview:row];
    }
}

- (void)searchBar:(UISearchBar *)searchBar textDidChange:(NSString *)searchText {
    [self reloadLibrary];
}

- (void)gameTapped:(UIButton *)sender {
    if (sender.tag < 0 || sender.tag >= _visibleGames.count) return;
    NSDictionary *game = _visibleGames[sender.tag];
    [self loadROMAtPath:game[@"path"] displayName:game[@"name"]];
}


- (NSString *)coverDirectoryPath {
    NSArray<NSString *> *documents =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *base = documents.firstObject;
    NSString *folder = [base stringByAppendingPathComponent:kReVeeCoverFolder];

    [[NSFileManager defaultManager]
        createDirectoryAtPath:folder
  withIntermediateDirectories:YES
                   attributes:nil
                        error:nullptr];

    return folder;
}

- (void)gameCoverLongPressed:(UILongPressGestureRecognizer *)gesture {
    if (gesture.state != UIGestureRecognizerStateBegan) return;
    UIButton *cover = (UIButton *)gesture.view;
    if (cover.tag < 0 || cover.tag >= _visibleGames.count) return;
    NSDictionary *game = _visibleGames[cover.tag];
#if !__has_feature(objc_arc)
    [_coverTargetROMPath release];
#endif
    _coverTargetROMPath = [game[@"path"] copy];

    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:game[@"name"] ?: @"Game" message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Choose Cover from Photos" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self->_choosingCover = YES;
        PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
        configuration.filter = [PHPickerFilter imagesFilter];
        configuration.selectionLimit = 1;
        PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
        picker.delegate = self;
        [self presentViewController:picker animated:YES completion:nil];
#if !__has_feature(objc_arc)
        [configuration release];
        [picker release];
#endif
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Choose Cover from Files" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        self->_choosingCover = YES;
        UTType *imageType = [UTType typeWithIdentifier:@"public.image"];
        UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[imageType] asCopy:YES];
        picker.delegate = self; picker.allowsMultipleSelection = NO;
        [self presentViewController:picker animated:YES completion:nil];
#if !__has_feature(objc_arc)
        [picker release];
#endif
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Delete Game" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        NSString *target = self->_coverTargetROMPath;
        for (NSInteger i = self->_libraryGames.count - 1; i >= 0; --i) {
            NSDictionary *g = self->_libraryGames[i];
            if ([g[@"path"] isEqualToString:target]) {
                NSString *coverPath = g[@"coverPath"];
                if (coverPath.length) [[NSFileManager defaultManager] removeItemAtPath:coverPath error:nullptr];
                [self removeAllStatesForROM:g[@"path"]];
                [[NSFileManager defaultManager] removeItemAtPath:g[@"path"] error:nullptr];
                [self->_libraryGames removeObjectAtIndex:i]; break;
            }
        }
        [self savePersistentLibrary]; [self reloadLibrary];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) { sheet.popoverPresentationController.sourceView = cover; sheet.popoverPresentationController.sourceRect = cover.bounds; }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)importCoverURL:(NSURL *)url {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];

    if (!data || !_coverTargetROMPath.length) {
        [self showError:@"Could not read cover image."];
        _choosingCover = NO;
        return;
    }

    NSString *ext = url.pathExtension.length ? url.pathExtension.lowercaseString : @"png";
    NSString *romID = [[_coverTargetROMPath lastPathComponent] stringByDeletingPathExtension];
    NSString *filename = [NSString stringWithFormat:@"%@.%@", romID, ext];
    NSString *destination = [[self coverDirectoryPath] stringByAppendingPathComponent:filename];

    NSError *error = nil;
    if (![data writeToFile:destination options:NSDataWritingAtomic error:&error]) {
        [self showError:@"Could not save cover image."];
        _choosingCover = NO;
        return;
    }

    for (NSInteger i = 0; i < _libraryGames.count; ++i) {
        NSDictionary *game = _libraryGames[i];
        if ([game[@"path"] isEqualToString:_coverTargetROMPath]) {
            NSMutableDictionary *updated = [game mutableCopy];
            updated[@"coverPath"] = destination;
            _libraryGames[i] = updated;
#if !__has_feature(objc_arc)
            [updated release];
#endif
            break;
        }
    }

    [self savePersistentLibrary];
    [self reloadLibrary];
    _choosingCover = NO;

#if !__has_feature(objc_arc)
    [_coverTargetROMPath release];
#endif
    _coverTargetROMPath = nil;
}


- (void)importCoverImage:(UIImage *)image {
    if (!image || !_coverTargetROMPath.length) {
        [self showError:@"Could not read cover image."];
        _choosingCover = NO;
        return;
    }

    NSData *data = UIImagePNGRepresentation(image);
    if (!data.length) {
        [self showError:@"Could not encode cover image."];
        _choosingCover = NO;
        return;
    }

    NSString *romID = [[_coverTargetROMPath lastPathComponent] stringByDeletingPathExtension];
    NSString *filename = [romID stringByAppendingPathExtension:@"png"];
    NSString *destination = [[self coverDirectoryPath] stringByAppendingPathComponent:filename];

    if (![data writeToFile:destination atomically:YES]) {
        [self showError:@"Could not save cover image."];
        _choosingCover = NO;
        return;
    }

    for (NSInteger i = 0; i < _libraryGames.count; ++i) {
        NSDictionary *game = _libraryGames[i];
        if ([game[@"path"] isEqualToString:_coverTargetROMPath]) {
            NSMutableDictionary *updated = [game mutableCopy];
            updated[@"coverPath"] = destination;
            _libraryGames[i] = updated;
#if !__has_feature(objc_arc)
            [updated release];
#endif
            break;
        }
    }

    [self savePersistentLibrary];
    [self reloadLibrary];
    _choosingCover = NO;
#if !__has_feature(objc_arc)
    [_coverTargetROMPath release];
#endif
    _coverTargetROMPath = nil;
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results {
    [picker dismissViewControllerAnimated:YES completion:nil];
    PHPickerResult *result = results.firstObject;
    if (!result) {
        _choosingCover = NO;
        return;
    }

    NSItemProvider *provider = result.itemProvider;
    if (![provider canLoadObjectOfClass:UIImage.class]) {
        [self showError:@"Could not read that photo."];
        _choosingCover = NO;
        return;
    }

    [provider loadObjectOfClass:UIImage.class completionHandler:^(UIImage *image, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (error || !image) {
                [self showError:@"Could not read that photo."];
                self->_choosingCover = NO;
                return;
            }
            [self importCoverImage:image];
        });
    }];
}


- (NSString *)romDirectoryPath {
    NSArray<NSString *> *documents =
        NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *base = documents.firstObject;
    NSString *folder = [base stringByAppendingPathComponent:kReVeeROMFolder];

    [[NSFileManager defaultManager]
        createDirectoryAtPath:folder
  withIntermediateDirectories:YES
                   attributes:nil
                        error:nullptr];

    return folder;
}

- (void)loadPersistentLibrary {
    NSArray *saved =
        [[NSUserDefaults standardUserDefaults]
            arrayForKey:kReVeeLibraryKey];

#if !__has_feature(objc_arc)
    [_libraryGames release];
#endif

    _libraryGames =
        [[NSMutableArray alloc] init];

    if (saved) {
        for (NSDictionary *game in saved) {
            NSString *path = game[@"path"];

            if (path.length &&
                [[NSFileManager defaultManager]
                    fileExistsAtPath:path]) {

                [_libraryGames addObject:game];
            }
        }
    }

    [self savePersistentLibrary];
}

- (void)savePersistentLibrary {
    [[NSUserDefaults standardUserDefaults] setObject:_libraryGames forKey:kReVeeLibraryKey];
}

- (void)showError:(NSString *)message {
    UIAlertController *alert =
        [UIAlertController alertControllerWithTitle:@"ReVee"
                                            message:message
                                     preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"OK" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)importROMURL:(NSURL *)url {
    BOOL scoped = [url startAccessingSecurityScopedResource];
    NSData *data = [NSData dataWithContentsOfURL:url];
    if (scoped) [url stopAccessingSecurityScopedResource];

    if (!data) {
        [self showError:@"Could not read ROM."];
        return;
    }

    NSString *original = url.lastPathComponent.length ? url.lastPathComponent : @"game.bin";
    NSString *displayName = [original stringByDeletingPathExtension];
    NSString *ext = original.pathExtension.length ? original.pathExtension : @"bin";

    NSString *filename =
        [NSString stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, ext];
    NSString *destination =
        [[self romDirectoryPath] stringByAppendingPathComponent:filename];

    NSError *error = nil;
    if (![data writeToFile:destination options:NSDataWritingAtomic error:&error]) {
        [self showError:@"Could not copy ROM into the ReVee library."];
        return;
    }

    [_libraryGames addObject:@{
        @"name": displayName,
        @"path": destination,
        @"originalFile": original
    }];

    [self savePersistentLibrary];
    [self reloadLibrary];
}

- (void)buildPlayerUI {
    _playerRoot = [[UIView alloc] init];
    _playerRoot.translatesAutoresizingMaskIntoConstraints = NO;
    _playerRoot.backgroundColor = [self bgColor];
    [self.view addSubview:_playerRoot];

    [NSLayoutConstraint activateConstraints:@[
        [_playerRoot.topAnchor constraintEqualToAnchor:self.view.topAnchor],
        [_playerRoot.leadingAnchor constraintEqualToAnchor:self.view.leadingAnchor],
        [_playerRoot.trailingAnchor constraintEqualToAnchor:self.view.trailingAnchor],
        [_playerRoot.bottomAnchor constraintEqualToAnchor:self.view.bottomAnchor]
    ]];

    UIButton *back = [self circleIcon:@"chevron.left" action:@selector(returnToLibrary)];
    UIButton *more = [self circleIcon:@"ellipsis" action:@selector(showPlayerMenu:)];
    _gameTitleLabel = [[UILabel alloc] init];
    _gameTitleLabel.translatesAutoresizingMaskIntoConstraints = NO;
    _gameTitleLabel.text = @"ReVee";
    _gameTitleLabel.textColor = UIColor.whiteColor;
    _gameTitleLabel.font = [UIFont systemFontOfSize:17 weight:UIFontWeightSemibold];
    _gameTitleLabel.textAlignment = NSTextAlignmentCenter;
    _gameTitleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
    _gameTitleLabel.hidden = YES;

    [_playerRoot addSubview:back];
    [_playerRoot addSubview:more];
    [_playerRoot addSubview:_gameTitleLabel];

    _screenView = [[UIImageView alloc] init];
    _screenView.translatesAutoresizingMaskIntoConstraints = NO;
    _screenView.backgroundColor = UIColor.blackColor;
    _screenView.contentMode = UIViewContentModeScaleAspectFit;
    _screenView.layer.cornerRadius = 16.0;
    _screenView.clipsToBounds = YES;
    _screenView.layer.magnificationFilter = kCAFilterNearest;
    _screenView.layer.borderWidth = 1.0;
    _screenView.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.07].CGColor;
    [_playerRoot addSubview:_screenView];

    UIView *controllerPanel = [[UIView alloc] init];
    controllerPanel.translatesAutoresizingMaskIntoConstraints = NO;
    controllerPanel.backgroundColor =
        [UIColor colorWithRed:0.20 green:0.17 blue:0.34 alpha:1.0];
    controllerPanel.layer.cornerRadius = 28.0;
    controllerPanel.layer.borderWidth = 1.0;
    controllerPanel.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.07].CGColor;
    [_playerRoot addSubview:controllerPanel];

    [NSLayoutConstraint activateConstraints:@[
        [back.topAnchor constraintEqualToAnchor:_playerRoot.safeAreaLayoutGuide.topAnchor constant:8],
        [back.leadingAnchor constraintEqualToAnchor:_playerRoot.leadingAnchor constant:18],
        [more.centerYAnchor constraintEqualToAnchor:back.centerYAnchor],
        [more.trailingAnchor constraintEqualToAnchor:_playerRoot.trailingAnchor constant:-18],

        [_gameTitleLabel.centerYAnchor constraintEqualToAnchor:back.centerYAnchor],
        [_gameTitleLabel.centerXAnchor constraintEqualToAnchor:_playerRoot.centerXAnchor],
        [_gameTitleLabel.leadingAnchor constraintGreaterThanOrEqualToAnchor:back.trailingAnchor constant:12],

        [_screenView.topAnchor constraintEqualToAnchor:back.bottomAnchor constant:14],
        [_screenView.leadingAnchor constraintEqualToAnchor:_playerRoot.leadingAnchor constant:14],
        [_screenView.trailingAnchor constraintEqualToAnchor:_playerRoot.trailingAnchor constant:-14],
        [_screenView.heightAnchor constraintEqualToAnchor:_screenView.widthAnchor multiplier:0.75],

        [controllerPanel.topAnchor constraintEqualToAnchor:_screenView.bottomAnchor constant:90],
        [controllerPanel.leadingAnchor constraintEqualToAnchor:_playerRoot.leadingAnchor constant:14],
        [controllerPanel.trailingAnchor constraintEqualToAnchor:_playerRoot.trailingAnchor constant:-14],
        [controllerPanel.heightAnchor constraintEqualToConstant:338]
    ]];

    [self buildControllerInView:controllerPanel];
}

- (void)returnToLibrary {
    // Leaving through ReVee's back button is an explicit "close game" action.
    // Do not autosave here: the next tap on the game should perform a clean boot.
    if (_currentROMPath.length) {
        [[NSFileManager defaultManager] removeItemAtPath:[self saveStatePathForROM:_currentROMPath] error:nullptr];
    }

    if (_displayLink) {
        [_displayLink invalidate];
        _displayLink = nil;
    }

    [_audioPlayer stop];
    [_audioPlayer reset];
    _vsmile.reset();
    _joyInput = VSmile::JoyInput{};
    _screenView.image = nil;
    [self setCurrentROMPathValue:nil];

    _playerRoot.hidden = YES;
    _libraryRoot.hidden = NO;
}

- (UIColor *)buttonColorForTag:(NSInteger)tag pressed:(BOOL)pressed {
    switch (tag) {
        case ReVeeButtonRed:
            return pressed ? [UIColor colorWithRed:1.0 green:0.16 blue:0.18 alpha:1.0]
                           : [UIColor colorWithRed:0.66 green:0.07 blue:0.09 alpha:1.0];
        case ReVeeButtonYellow:
            return pressed ? [UIColor colorWithRed:1.0 green:0.84 blue:0.16 alpha:1.0]
                           : [UIColor colorWithRed:0.72 green:0.54 blue:0.04 alpha:1.0];
        case ReVeeButtonBlue:
            return pressed ? [UIColor colorWithRed:0.20 green:0.56 blue:1.0 alpha:1.0]
                           : [UIColor colorWithRed:0.06 green:0.29 blue:0.68 alpha:1.0];
        case ReVeeButtonGreen:
            return pressed ? [UIColor colorWithRed:0.18 green:0.82 blue:0.36 alpha:1.0]
                           : [UIColor colorWithRed:0.06 green:0.45 blue:0.17 alpha:1.0];
        case ReVeeButtonEnter:
            return pressed ? [UIColor colorWithRed:1.0 green:0.58 blue:0.10 alpha:1.0]
                           : [UIColor colorWithRed:0.72 green:0.31 blue:0.03 alpha:1.0];
        default:
            return [UIColor colorWithWhite:(pressed ? 0.38 : 0.22) alpha:1.0];
    }
}

- (UIButton *)roundButton:(NSString *)title tag:(NSInteger)tag size:(CGFloat)size {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.tag = tag;
    b.backgroundColor = [self buttonColorForTag:tag pressed:NO];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:13 weight:UIFontWeightBold];
    b.layer.cornerRadius = size / 2.0;
    b.layer.borderWidth = 3.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.15].CGColor;
    b.layer.shadowColor = [self buttonColorForTag:tag pressed:YES].CGColor;
    b.layer.shadowOpacity = 0.0;
    b.layer.shadowRadius = 15.0;
    b.layer.shadowOffset = CGSizeZero;

    [b addTarget:self action:@selector(controllerButtonDown:) forControlEvents:UIControlEventTouchDown];
    [b addTarget:self action:@selector(controllerButtonUp:)
     forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    [NSLayoutConstraint activateConstraints:@[
        [b.widthAnchor constraintEqualToConstant:size],
        [b.heightAnchor constraintEqualToConstant:size]
    ]];
    return b;
}

- (UIButton *)smallButton:(NSString *)title tag:(NSInteger)tag {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeCustom];
    b.translatesAutoresizingMaskIntoConstraints = NO;
    b.tag = tag;
    b.backgroundColor = [self buttonColorForTag:tag pressed:NO];
    [b setTitle:title forState:UIControlStateNormal];
    [b setTitleColor:[UIColor colorWithWhite:0.92 alpha:1.0] forState:UIControlStateNormal];
    b.titleLabel.font = [UIFont systemFontOfSize:11 weight:UIFontWeightBold];
    b.layer.cornerRadius = 16.0;
    b.layer.borderWidth = 1.0;
    b.layer.borderColor = [UIColor colorWithWhite:1.0 alpha:0.08].CGColor;

    [b addTarget:self action:@selector(controllerButtonDown:) forControlEvents:UIControlEventTouchDown];
    [b addTarget:self action:@selector(controllerButtonUp:)
     forControlEvents:UIControlEventTouchUpInside | UIControlEventTouchUpOutside | UIControlEventTouchCancel];

    [NSLayoutConstraint activateConstraints:@[
        [b.widthAnchor constraintEqualToConstant:54],
        [b.heightAnchor constraintEqualToConstant:32]
    ]];
    return b;
}

- (void)buildControllerInView:(UIView *)controllerArea {
    _joystick = [[ReVeeJoystickView alloc] init];
    _joystick.translatesAutoresizingMaskIntoConstraints = NO;
    _joystick.delegate = self;
    [controllerArea addSubview:_joystick];

    UIButton *help = [self smallButton:@"?" tag:ReVeeButtonHelp];
    UIButton *abc = [self smallButton:@"ABC" tag:ReVeeButtonABC];
    UIButton *back = [self smallButton:@"↩︎" tag:ReVeeButtonBack];

    UIStackView *small =
        [[UIStackView alloc] initWithArrangedSubviews:@[help, abc, back]];
    small.translatesAutoresizingMaskIntoConstraints = NO;
    small.axis = UILayoutConstraintAxisVertical;
    small.alignment = UIStackViewAlignmentCenter;
    small.spacing = 7.0;
    [controllerArea addSubview:small];

    UIView *pad = [[UIView alloc] init];
    pad.translatesAutoresizingMaskIntoConstraints = NO;
    [controllerArea addSubview:pad];

    UIButton *yellow = [self roundButton:@"" tag:ReVeeButtonYellow size:60];
    UIButton *red = [self roundButton:@"" tag:ReVeeButtonRed size:60];
    UIButton *blue = [self roundButton:@"" tag:ReVeeButtonBlue size:60];
    UIButton *green = [self roundButton:@"" tag:ReVeeButtonGreen size:60];

    [pad addSubview:yellow];
    [pad addSubview:red];
    [pad addSubview:blue];
    [pad addSubview:green];

    UIButton *enter = [self roundButton:@"ENTER" tag:ReVeeButtonEnter size:92];
    enter.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightHeavy];
    [controllerArea addSubview:enter];

    [NSLayoutConstraint activateConstraints:@[
        [small.leadingAnchor constraintEqualToAnchor:controllerArea.leadingAnchor constant:12],
        [small.topAnchor constraintEqualToAnchor:controllerArea.topAnchor constant:28],

        [_joystick.leadingAnchor constraintEqualToAnchor:controllerArea.leadingAnchor constant:28],
        [_joystick.centerYAnchor constraintEqualToAnchor:controllerArea.centerYAnchor constant:48],
        [_joystick.widthAnchor constraintEqualToConstant:165],
        [_joystick.heightAnchor constraintEqualToConstant:165],

        [pad.trailingAnchor constraintEqualToAnchor:controllerArea.trailingAnchor constant:-16],
        [pad.topAnchor constraintEqualToAnchor:controllerArea.topAnchor constant:30],
        [pad.widthAnchor constraintEqualToConstant:180],
        [pad.heightAnchor constraintEqualToConstant:180],

        [yellow.centerXAnchor constraintEqualToAnchor:pad.centerXAnchor],
        [yellow.topAnchor constraintEqualToAnchor:pad.topAnchor],

        [red.leadingAnchor constraintEqualToAnchor:pad.leadingAnchor],
        [red.centerYAnchor constraintEqualToAnchor:pad.centerYAnchor],

        [blue.trailingAnchor constraintEqualToAnchor:pad.trailingAnchor],
        [blue.centerYAnchor constraintEqualToAnchor:pad.centerYAnchor],

        [green.centerXAnchor constraintEqualToAnchor:pad.centerXAnchor],
        [green.bottomAnchor constraintEqualToAnchor:pad.bottomAnchor],

        [enter.centerXAnchor constraintEqualToAnchor:pad.centerXAnchor],
        [enter.topAnchor constraintEqualToAnchor:pad.bottomAnchor constant:8]
    ]];
}


- (void)joystickX:(int)x y:(int)y {
    _joyInput.x = x;
    _joyInput.y = y;
}

- (void)setButton:(NSInteger)tag pressed:(bool)pressed {
    switch (tag) {
        case ReVeeButtonRed: _joyInput.red = pressed; break;
        case ReVeeButtonYellow: _joyInput.yellow = pressed; break;
        case ReVeeButtonBlue: _joyInput.blue = pressed; break;
        case ReVeeButtonGreen: _joyInput.green = pressed; break;
        case ReVeeButtonEnter: _joyInput.enter = pressed; break;
        case ReVeeButtonHelp: _joyInput.help = pressed; break;
        case ReVeeButtonABC: _joyInput.abc = pressed; break;
        case ReVeeButtonBack: _joyInput.back = pressed; break;
    }
}

- (void)controllerButtonDown:(UIButton *)button {
    [self setButton:button.tag pressed:true];
    button.backgroundColor = [self buttonColorForTag:button.tag pressed:YES];
    button.layer.shadowColor = [self buttonColorForTag:button.tag pressed:YES].CGColor;
    button.layer.shadowOpacity = 0.95;
    button.layer.shadowRadius = 15.0;

    [UIView animateWithDuration:0.06 animations:^{
        button.transform = CGAffineTransformMakeScale(0.92, 0.92);
    }];
}

- (void)controllerButtonUp:(UIButton *)button {
    [self setButton:button.tag pressed:false];
    button.backgroundColor = [self buttonColorForTag:button.tag pressed:NO];
    button.layer.shadowOpacity = 0.0;

    [UIView animateWithDuration:0.08 animations:^{
        button.transform = CGAffineTransformIdentity;
    }];
}

- (void)openROM {
    UTType *dataType = [UTType typeWithIdentifier:@"public.data"];
    UIDocumentPickerViewController *picker =
        [[UIDocumentPickerViewController alloc] initForOpeningContentTypes:@[dataType] asCopy:YES];

    picker.delegate = self;
    picker.allowsMultipleSelection = NO;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)documentPicker:(UIDocumentPickerViewController *)controller
 didPickDocumentsAtURLs:(NSArray<NSURL *> *)urls {
    NSURL *url = urls.firstObject;
    if (!url) {
        _choosingCover = NO;
        return;
    }

    if (_choosingCover) {
        [self importCoverURL:url];
        return;
    }

    [self importROMURL:url];
}

- (void)documentPickerWasCancelled:(UIDocumentPickerViewController *)controller {
    _choosingCover = NO;
}

- (void)loadROMAtPath:(NSString *)path displayName:(NSString *)displayName {
    NSData *romData = [NSData dataWithContentsOfFile:path];
    if (!romData) {
        [self showError:@"Could not read ROM."];
        return;
    }

    auto cartrom = std::make_unique<VSmile::CartRomType>();
    cartrom->fill(0);

    const size_t copySize =
        std::min((size_t)romData.length, sizeof(VSmile::CartRomType));

    std::memcpy(cartrom->data(), romData.bytes, copySize);

    auto sysrom = std::make_unique<VSmile::SysRomType>();
    sysrom->fill(0);

    for (int i = 0xfffc0; i < 0xfffdc; i += 2) {
        (*sysrom)[i + 1] = 0x31;
    }

    _vsmile = std::make_unique<VSmile>(
        std::move(sysrom),
        std::move(cartrom),
        VSmile::CartType::STANDARD,
        nullptr,
        0xe,
        true,
        VideoTiming::PAL
    );

    _vsmile->Reset();
    [self setCurrentROMPathValue:path];
    [self loadStateIfExistsForROM:path];
    _joyInput = VSmile::JoyInput{};

    _gameTitleLabel.text = displayName.length ? displayName : @"V.Smile Game";

    _libraryRoot.hidden = YES;
    _playerRoot.hidden = NO;

    [self ensureAudioRunning];
    if (_displayLink) [_displayLink invalidate];

    _emulationAccumulator = 0.0;
    _displayLink =
        [CADisplayLink displayLinkWithTarget:self selector:@selector(runFrame:)];
    [_displayLink addToRunLoop:[NSRunLoop mainRunLoop] forMode:NSRunLoopCommonModes];
}


- (NSString *)stateDirectoryPath {
    NSString *docs = [NSSearchPathForDirectoriesInDomains(NSDocumentDirectory, NSUserDomainMask, YES) firstObject];
    NSString *dir = [docs stringByAppendingPathComponent:@"ReVeeStates"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir withIntermediateDirectories:YES attributes:nil error:nullptr];
    return dir;
}

- (NSString *)manualStatePathForROM:(NSString *)romPath slot:(NSInteger)slot {
    NSString *name = romPath.lastPathComponent;
    NSString *filename = [NSString stringWithFormat:@"%@.slot%ld.state", name, (long)slot];
    return [[self stateDirectoryPath] stringByAppendingPathComponent:filename];
}

- (BOOL)writeCurrentStateToPath:(NSString *)path {
    if (!_vsmile || !path.length) return NO;
    std::vector<uint8_t> state = _vsmile->SaveState();
    if (state.empty()) return NO;
    NSData *data = [NSData dataWithBytes:state.data() length:state.size()];
    return [data writeToFile:path atomically:YES];
}

- (BOOL)loadStateFromPath:(NSString *)path {
    if (!_vsmile || !path.length) return NO;
    NSData *data = [NSData dataWithContentsOfFile:path];
    if (!data.length) return NO;
    const uint8_t *bytes = (const uint8_t *)data.bytes;
    std::vector<uint8_t> state(bytes, bytes + data.length);
    return _vsmile->LoadState(state);
}

- (NSString *)slotSubtitleForPath:(NSString *)path {
    NSDictionary *attrs = [[NSFileManager defaultManager] attributesOfItemAtPath:path error:nullptr];
    NSDate *date = attrs[NSFileModificationDate];
    if (!date) return @"Empty";
    NSDateFormatter *formatter = [[NSDateFormatter alloc] init];
    formatter.dateStyle = NSDateFormatterShortStyle;
    formatter.timeStyle = NSDateFormatterShortStyle;
    NSString *text = [formatter stringFromDate:date];
#if !__has_feature(objc_arc)
    [formatter release];
#endif
    return text ?: @"Saved";
}

- (void)showSaveSlotsFromView:(UIView *)sourceView {
    if (!_vsmile || !_currentROMPath.length) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Save State" message:@"Choose a slot" preferredStyle:UIAlertControllerStyleActionSheet];
    for (NSInteger slot = 1; slot <= 5; ++slot) {
        NSString *path = [self manualStatePathForROM:_currentROMPath slot:slot];
        NSString *title = [NSString stringWithFormat:@"Slot %ld — %@", (long)slot, [self slotSubtitleForPath:path]];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *slotPath = [self manualStatePathForROM:self->_currentROMPath slot:slot];
            if (![self writeCurrentStateToPath:slotPath]) [self showError:@"Could not save this state."];
        }]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = sourceView ?: self.view;
        sheet.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)showLoadSlotsFromView:(UIView *)sourceView {
    if (!_vsmile || !_currentROMPath.length) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:@"Load State" message:@"Choose a saved slot" preferredStyle:UIAlertControllerStyleActionSheet];
    BOOL found = NO;
    for (NSInteger slot = 1; slot <= 5; ++slot) {
        NSString *path = [self manualStatePathForROM:_currentROMPath slot:slot];
        if (![[NSFileManager defaultManager] fileExistsAtPath:path]) continue;
        found = YES;
        NSString *title = [NSString stringWithFormat:@"Slot %ld — %@", (long)slot, [self slotSubtitleForPath:path]];
        [sheet addAction:[UIAlertAction actionWithTitle:title style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
            NSString *slotPath = [self manualStatePathForROM:self->_currentROMPath slot:slot];
            if (![self loadStateFromPath:slotPath]) [self showError:@"This save state is invalid or incompatible."];
        }]];
    }
    if (!found) {
        [sheet addAction:[UIAlertAction actionWithTitle:@"No saved slots yet" style:UIAlertActionStyleDefault handler:nil]];
    }
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = sourceView ?: self.view;
        sheet.popoverPresentationController.sourceRect = sourceView ? sourceView.bounds : self.view.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)restartCurrentGame {
    if (!_vsmile) return;
    _vsmile->Reset();
    _joyInput = VSmile::JoyInput{};
    _emulationAccumulator = 0.0;
    _screenView.image = nil;
    [_audioPlayer stop];
    [_audioPlayer reset];
    [self ensureAudioRunning];
}

- (void)showPlayerMenu:(UIButton *)sender {
    if (!_vsmile) return;
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:nil message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Save State" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self showSaveSlotsFromView:sender]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Load State" style:UIAlertActionStyleDefault handler:^(UIAlertAction *a) {
        dispatch_async(dispatch_get_main_queue(), ^{ [self showLoadSlotsFromView:sender]; });
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Restart Game" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) {
        [self restartCurrentGame];
    }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    if (sheet.popoverPresentationController) {
        sheet.popoverPresentationController.sourceView = sender;
        sheet.popoverPresentationController.sourceRect = sender.bounds;
    }
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)removeAllStatesForROM:(NSString *)romPath {
    if (!romPath.length) return;
    [[NSFileManager defaultManager] removeItemAtPath:[self saveStatePathForROM:romPath] error:nullptr];
    for (NSInteger slot = 1; slot <= 5; ++slot) {
        [[NSFileManager defaultManager] removeItemAtPath:[self manualStatePathForROM:romPath slot:slot] error:nullptr];
    }
}

- (void)setCurrentROMPathValue:(NSString *)path {
#if __has_feature(objc_arc)
    _currentROMPath = [path copy];
#else
    NSString *copy = [path copy]; [_currentROMPath release]; _currentROMPath = copy;
#endif
}

- (NSString *)saveStatePathForROM:(NSString *)romPath {
    NSString *name = romPath.lastPathComponent;
    return [[self stateDirectoryPath] stringByAppendingPathComponent:[name stringByAppendingPathExtension:@"state"]];
}

- (void)saveCurrentState {
    if (!_vsmile || !_currentROMPath.length) return;
    NSString *path = [self saveStatePathForROM:_currentROMPath];
    if (![self writeCurrentStateToPath:path]) NSLog(@"ReVee: failed to save state %@", path);
}

- (void)loadStateIfExistsForROM:(NSString *)romPath {
    NSString *path = [self saveStatePathForROM:romPath];
    if (![[NSFileManager defaultManager] fileExistsAtPath:path] || !_vsmile) return;
    if (![self loadStateFromPath:path]) NSLog(@"ReVee: incompatible/corrupt save state; starting fresh.");
}

- (void)ensureAudioRunning {
    if (_audioEngine.isRunning && _audioPlayer.isPlaying) return;
    NSError *error = nil;
    AVAudioSession *session = [AVAudioSession sharedInstance];
    @try {
        if (![session setCategory:AVAudioSessionCategoryAmbient mode:AVAudioSessionModeDefault options:0 error:&error] ||
            ![session setActive:YES error:&error]) {
            NSLog(@"ReVee audio session unavailable: %@", error);
            return;
        }
        if (!_audioEngine) {
            _audioEngine = [[AVAudioEngine alloc] init];
            _audioPlayer = [[AVAudioPlayerNode alloc] init];
            _audioFormat = [[AVAudioFormat alloc] initStandardFormatWithSampleRate:48000.0 channels:2];
            [_audioEngine attachNode:_audioPlayer];
            [_audioEngine connect:_audioPlayer to:_audioEngine.mainMixerNode format:_audioFormat];
        }
        if (!_audioEngine.isRunning && ![_audioEngine startAndReturnError:&error]) {
            NSLog(@"ReVee audio engine unavailable: %@", error);
            return;
        }
        if (!_audioPlayer.isPlaying) [_audioPlayer play];
    } @catch (NSException *exception) {
        NSLog(@"ReVee audio initialization failed: %@", exception);
    }
}

- (void)playCoreAudio:(std::span<uint16_t>)samples {
    if (samples.size() < 2 || !_audioEngine.isRunning || !_audioPlayer.isPlaying || !_audioFormat) return;

    const double inputRate = 281250.0;
    const double outputRate = 48000.0;
    const size_t inputFrames = samples.size() / 2;

    if (inputFrames == 0) return;

    AVAudioFrameCount outputFrames =
        (AVAudioFrameCount)std::max<size_t>(
            1,
            (size_t)llround(inputFrames * outputRate / inputRate)
        );

    AVAudioPCMBuffer *buffer =
        [[AVAudioPCMBuffer alloc] initWithPCMFormat:_audioFormat
                                      frameCapacity:outputFrames];

    buffer.frameLength = outputFrames;

    float * const *channels = buffer.floatChannelData;
    if (!channels) {
#if !__has_feature(objc_arc)
        [buffer release];
#endif
        return;
    }

    for (AVAudioFrameCount i = 0; i < outputFrames; ++i) {
        double srcPos = ((double)i * inputRate) / outputRate;
        size_t index = (size_t)srcPos;
        double fraction = srcPos - (double)index;

        if (index >= inputFrames) {
            index = inputFrames - 1;
            fraction = 0.0;
        }

        size_t next = std::min(index + 1, inputFrames - 1);

        for (int ch = 0; ch < 2; ++ch) {
            float a = ((int)samples[index * 2 + ch] - 32768) / 32768.0f;
            float b = ((int)samples[next * 2 + ch] - 32768) / 32768.0f;
            channels[ch][i] = a + (b - a) * (float)fraction;
        }
    }

    @try {
        [_audioPlayer scheduleBuffer:buffer completionHandler:nil];
    } @catch (NSException *exception) {
        NSLog(@"ReVee audio scheduling failed: %@", exception);
    }
#if !__has_feature(objc_arc)
    [buffer release];
#endif
}

- (void)runFrame:(CADisplayLink *)link {
    if (!_vsmile) return;

    _emulationAccumulator += link.targetTimestamp - link.timestamp;
    const double frameDuration = 1.0 / 50.0;

    if (_emulationAccumulator < frameDuration) return;
    _emulationAccumulator -= frameDuration;

    _vsmile->UpdateJoystick(_joyInput);
    _vsmile->RunFrame();

    std::span<uint16_t> audio = _vsmile->GetAudio();
    [self playCoreAudio:audio];

    std::span<uint8_t> framebuffer = _vsmile->GetPicture();
    if (framebuffer.size() < 320 * 240 * 2) return;

    const uint16_t *pixels =
        reinterpret_cast<const uint16_t *>(framebuffer.data());

    for (size_t i = 0; i < 320 * 240; ++i) {
        const uint16_t pixel = pixels[i];

        const uint8_t r5 = (pixel >> 10) & 0x1F;
        const uint8_t g5 = (pixel >> 5) & 0x1F;
        const uint8_t b5 = pixel & 0x1F;

        _rgbaBuffer[i * 4 + 0] = (r5 << 3) | (r5 >> 2);
        _rgbaBuffer[i * 4 + 1] = (g5 << 3) | (g5 >> 2);
        _rgbaBuffer[i * 4 + 2] = (b5 << 3) | (b5 >> 2);
        _rgbaBuffer[i * 4 + 3] = 255;
    }

    CGColorSpaceRef colorSpace = CGColorSpaceCreateDeviceRGB();

    CFDataRef frameData = CFDataCreate(kCFAllocatorDefault, _rgbaBuffer.data(), _rgbaBuffer.size());
    if (!frameData) { CGColorSpaceRelease(colorSpace); return; }
    CGDataProviderRef provider = CGDataProviderCreateWithCFData(frameData);
    CFRelease(frameData);
    if (!provider) { CGColorSpaceRelease(colorSpace); return; }

    CGBitmapInfo bitmapInfo =
        (CGBitmapInfo)(kCGBitmapByteOrderDefault | kCGImageAlphaLast);

    CGImageRef cgImage =
        CGImageCreate(
            320,
            240,
            8,
            32,
            320 * 4,
            colorSpace,
            bitmapInfo,
            provider,
            nullptr,
            false,
            kCGRenderingIntentDefault
        );

    if (cgImage) {
        _screenView.image =
            [UIImage imageWithCGImage:cgImage
                               scale:1.0
                         orientation:UIImageOrientationUp];
        CGImageRelease(cgImage);
    }

    CGDataProviderRelease(provider);
    CGColorSpaceRelease(colorSpace);
}

- (UIInterfaceOrientationMask)supportedInterfaceOrientations {
    return UIInterfaceOrientationMaskPortrait;
}

- (void)dealloc {
    [_displayLink invalidate];
    [_audioPlayer stop];
    [_audioEngine stop];

#if !__has_feature(objc_arc)
    [_libraryGames release];
    [_visibleGames release];
    [_coverTargetROMPath release];
    [_currentROMPath release];
    [super dealloc];
#endif
}

@end

@interface ReVeeAppDelegate : UIResponder <UIApplicationDelegate>
@property(strong, nonatomic) UIWindow *window;
@end

@implementation ReVeeAppDelegate

- (BOOL)application:(UIApplication *)application
didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
    self.window =
        [[UIWindow alloc] initWithFrame:[UIScreen mainScreen].bounds];

    ReVeeViewController *viewController =
        [[ReVeeViewController alloc] init];

    self.window.rootViewController = viewController;
    [self.window makeKeyAndVisible];

    return YES;
}

- (void)applicationDidEnterBackground:(UIApplication *)application {
    ReVeeViewController *vc = (ReVeeViewController *)self.window.rootViewController;
    [vc saveCurrentState];
}

@end

int main(int argc, char *argv[]) {
    @autoreleasepool {
        return UIApplicationMain(
            argc,
            argv,
            nil,
            NSStringFromClass([ReVeeAppDelegate class])
        );
    }
}
